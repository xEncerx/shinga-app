import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shinga/features/settings/application/ad_blocker_control.dart';
import 'package:shinga/features/settings/domain/domain.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// Serializes changes to the engine shared by the reader and settings.
class AdBlockerService implements AdBlockerControl, WebViewObserver {
  /// Borrows the settings repository and forwards engine events to the app observer.
  AdBlockerService({required this._settingsRepository, required this._observer});

  final AppSettingsRepository _settingsRepository;
  final WebViewObserver _observer;
  final _engine = AdblockService();
  final _status = ValueNotifier<FilterStatus>((rules: null, failed: false, clearing: false));
  @override
  ValueListenable<FilterStatus> get status => _status;
  StreamSubscription<AppSettings>? _subscription;
  AppSettings _latest = AppSettings.defaults;
  bool _initialized = false;
  bool _failed = false;
  bool _clearing = false;
  Future<void> _work = Future.value();
  Future<void>? _disposal;

  /// Starts synchronization without waiting for remote filter downloads.
  Future<AdblockService> initialize() async {
    if (!AdblockService.supportedPlatforms.contains(defaultTargetPlatform)) {
      return _engine..isEnabled = false;
    }
    final result = await _settingsRepository.getSettings();
    final settings = result.fold((failure) => throw failure, (settings) => settings);
    _latest = settings;
    _engine.isEnabled = settings.isAdBlockerEnabled;
    _enqueueBuild();
    _subscription = _settingsRepository.watchSettings().listen((settings) {
      final changed = !listEquals(
        _latest.adBlockerFilterSubscriptions,
        settings.adBlockerFilterSubscriptions,
      );
      _latest = settings;
      _engine.isEnabled = settings.isAdBlockerEnabled;
      if (changed) _enqueueBuild();
    }, onError: _report);
    return _engine;
  }

  void _enqueueBuild() {
    final sources = _latest.adBlockerFilterSubscriptions;
    _work = _work
        .then((_) async {
          if (_disposal != null || !listEquals(sources, _latest.adBlockerFilterSubscriptions)) {
            return;
          }
          _failed = false;
          _status.value = (rules: null, failed: false, clearing: false);
          final subscriptions = [for (final source in sources) FilterSubscription(url: source.url)];
          if (_initialized) {
            await _engine.updateSubscriptions(subscriptions);
          } else {
            await _engine.init(
              observer: this,
              subscriptions: subscriptions,
              observabilityOptions: const WebViewObservabilityOptions(
                emitBlockedRequests: false,
                emitCosmeticInjections: false,
                emitScriptletInjections: false,
              ),
            );
            _initialized = true;
          }
          _publish();
        })
        .catchError(_report);
  }

  void _publish() {
    if (_disposal != null) return;
    _status.value = (
      rules: _engine.isReady.value ? _engine.ruleCount : null,
      failed: _failed,
      clearing: _clearing,
    );
  }

  void _report(Object error, StackTrace stack) {
    _failed = true;
    _publish();
    _observer.onError(EngineBuildFailed('Filter synchronization failed (${error.runtimeType})'));
  }

  @override
  void onError(WebViewError error) {
    if (!_clearing) {
      _failed = true;
      _publish();
    }
    _observer.onError(error);
  }

  @override
  void onEvent(WebViewEvent event) {
    if (event is EngineCompiled || event is EngineRestoredFromCache) _publish();
    _observer.onEvent(event);
  }

  @override
  Future<void> retry() {
    if (_failed && !_clearing && _disposal == null) {
      _failed = false;
      _enqueueBuild();
    }
    return _work;
  }

  @override
  Future<bool> clearCache() async {
    if (!_initialized || _clearing || !_engine.isReady.value || _disposal != null) return false;
    _clearing = true;
    _publish();
    var cleared = false;
    _work = _work.then((_) async {
      try {
        // The engine invalidates the in-memory rules synchronously, before
        // the worker finishes deleting the disk cache.
        final clear = _engine.clearCache();
        _publish();
        await clear;
        cleared = true;
      } on Object catch (error) {
        _observer.onError(IsolateCrashError('Cache clearing failed (${error.runtimeType})'));
      } finally {
        _clearing = false;
        _publish();
      }
    });
    await _work;
    return cleared;
  }

  /// Drains admitted work before releasing the shared engine.
  Future<void> dispose() => _disposal ??= _dispose();
  Future<void> _dispose() async {
    try {
      await _subscription?.cancel();
    } finally {
      await _work;
      _engine.dispose();
      _status.dispose();
    }
  }
}
