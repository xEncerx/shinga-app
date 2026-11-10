import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/i18n/translations.g.dart';

/// A service that manages application localization based on user settings.
class LocalizationService {
  /// Creates a [LocalizationService] instance.
  LocalizationService(this._settingsRepository);

  /// The repository used to access application settings.
  final AppSettingsRepository _settingsRepository;
  StreamSubscription<AppLanguage>? _subscription;
  AppLanguage? _currentLanguage;
  Future<void> _work = Future<void>.value();
  bool _disposed = false;
  Future<void>? _disposal;

  /// Initializes the localization service and subscribes to settings changes.
  Future<void> initialize() async {
    final result = await _settingsRepository.getSettings();
    await result.fold(
      (failure) => throw failure,
      (settings) => _setLocale(settings.language),
    );

    _subscription = _settingsRepository
        .watchSettings()
        .map((settings) => settings.language)
        .distinct()
        .listen(
          (language) {
            _work = _work
                .then((_) async {
                  if (!_disposed) await _setLocale(language);
                })
                .catchError((Object error, StackTrace stack) {
                  FlutterError.reportError(
                    FlutterErrorDetails(
                      exception: error,
                      stack: stack,
                      context: ErrorDescription('while synchronizing locale'),
                    ),
                  );
                });
          },
          onError: (Object error, StackTrace stack) => FlutterError.reportError(
            FlutterErrorDetails(exception: error, stack: stack),
          ),
        );
  }

  Future<void> _setLocale(AppLanguage language) async {
    if (_currentLanguage == language) return;
    await _updateLocale(language);
    _currentLanguage = language;
  }

  Future<void> _updateLocale(AppLanguage language) async {
    switch (language) {
      case AppLanguage.ru:
        await LocaleSettings.setLocale(AppLocale.ru);
      case AppLanguage.en:
        await LocaleSettings.setLocale(AppLocale.en);
      case AppLanguage.system:
        await LocaleSettings.useDeviceLocale();
    }
  }

  /// Disposes the subscription to settings changes.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    try {
      await _subscription?.cancel();
    } finally {
      await _work;
    }
  }
}
