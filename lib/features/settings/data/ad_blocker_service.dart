// ignore_for_file: document_ignores

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shinga/features/settings/domain/domain.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// A service that manages the ad blocker functionality, including initialization and settings synchronization.
class AdBlockerService {
  /// Creates an [AdBlockerService] instance.
  AdBlockerService({
    required this._settingsRepository,
    required this._observer,
  });

  final AppSettingsRepository _settingsRepository;
  final WebViewObserver _observer;
  StreamSubscription<AppSettings>? _subscription;
  AppSettings _latestSettings = AppSettings.defaults;
  bool _isDisposed = false;
  Future<void> _work = Future<void>.value();
  Future<void>? _disposal;

  final _adBlocker = AdblockService();

  /// Initializes the ad blocker service and subscribes to settings changes.
  Future<AdblockService> initialize() async {
    final result = await _settingsRepository.getSettings();
    final appSettings = result.fold(
      (failure) => throw failure,
      (settings) => settings,
    );
    _latestSettings = appSettings;
    _adBlocker.isEnabled = appSettings.isAdBlockerEnabled;

    final subs = appSettings.adBlockerFilterSubscriptions
        .map((v) => FilterSubscription(url: v.url))
        .toList();

    _enqueue(() async {
      await _adBlocker.init(
        observer: _observer,
        observabilityOptions: const WebViewObservabilityOptions(
          // ignore: avoid_redundant_argument_values
          emitAllowedRequests: false,
          emitBlockedRequests: false,
          emitCosmeticInjections: false,
          emitScriptletInjections: false,
        ),
        subscriptions: subs,
      );
      if (!_isDisposed) await _applySettings(_latestSettings);
    });
    _subscription = _settingsRepository.watchSettings().listen(
      (settings) {
        _latestSettings = settings;
        _enqueue(() async {
          if (_adBlocker.isReady.value) await _applySettings(settings);
        });
      },
      onError: _report,
    );

    return _adBlocker;
  }

  void _enqueue(Future<void> Function() work) {
    _work = _work
        .then((_) async {
          if (!_isDisposed) await work();
        })
        .catchError(_report);
  }

  void _report(Object error, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        context: ErrorDescription('while synchronizing ad blocker settings'),
      ),
    );
  }

  Future<void> _applySettings(AppSettings settings) async {
    if (settings.isAdBlockerEnabled != _adBlocker.isEnabled) {
      _adBlocker.isEnabled = settings.isAdBlockerEnabled;
    }

    final subscriptions = settings.adBlockerFilterSubscriptions
        .map((subscription) => FilterSubscription(url: subscription.url))
        .toList();
    if (!listEquals(subscriptions, _adBlocker.subscriptions)) {
      await _adBlocker.updateSubscriptions(subscriptions);
    }
  }

  /// Disposes the subscription to settings changes.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _isDisposed = true;
    try {
      await _subscription?.cancel();
    } finally {
      await _work;
      _adBlocker.dispose();
    }
  }
}
