import 'dart:convert';

import 'package:shinga/core/core.dart';
import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/core/storage/storage_exception_guard.dart';
import 'package:shinga/features/settings/data/exception_mapper.dart';
import 'package:shinga/features/settings/domain/domain.dart';

/// Implements [AppSettingsRepository] with a transactional Drift DAO.
class AppSettingsRepositoryImpl implements AppSettingsRepository {
  /// Creates an [AppSettingsRepositoryImpl] instance.
  const AppSettingsRepositoryImpl(this._dao);

  final AppSettingsDao _dao;

  @override
  Future<Either<AppFailure, AppSettings>> getSettings() {
    return ExceptionMapper.guard(() async {
      final stored = await StorageExceptionGuard.read(_dao.getSettings);
      return stored?.toDomain() ?? AppSettings.defaults;
    });
  }

  @override
  Future<Either<AppFailure, void>> saveSettings(AppSettings settings) {
    return ExceptionMapper.guardVoid(() async {
      await _saveSettings(settings);
    });
  }

  @override
  Future<Either<AppFailure, void>> updateSettings(
    AppSettings Function(AppSettings current) update,
  ) {
    return ExceptionMapper.guardVoid(() async {
      await StorageExceptionGuard.write(
        () => _dao.updateSettings(
          (stored) => _toStoredSettings(
            update(stored?.toDomain() ?? AppSettings.defaults),
          ),
        ),
      );
    });
  }

  @override
  Stream<AppSettings> watchSettings() =>
      _dao.watchSettings().map((stored) => stored?.toDomain() ?? AppSettings.defaults).distinct();

  Future<void> _saveSettings(AppSettings settings) {
    final stored = _toStoredSettings(settings);
    return StorageExceptionGuard.write(
      () => _dao.saveSettings(
        settings: stored.settings.toCompanion(true),
        filterSubscriptionUrls: stored.filterSubscriptionUrls,
      ),
    );
  }

  StoredAppSettings _toStoredSettings(AppSettings settings) => StoredAppSettings(
    settings: AppSettingsRow(
      id: 1,
      readMode: _readModes[settings.readMode]!,
      titleButtonStyle: _buttonStyles[settings.titleButtonStyle]!,
      themeMode: _themeModes[settings.themeMode]!,
      colorScheme: _colorSchemes[settings.colorScheme]!,
      language: _languages[settings.language]!,
      isAdBlockerEnabled: settings.isAdBlockerEnabled,
      pluginHeaders: jsonEncode(settings.pluginHeaders),
    ),
    filterSubscriptionUrls: settings.adBlockerFilterSubscriptions
        .map((subscription) => subscription.url)
        .toList(),
  );
}

extension on StoredAppSettings {
  AppSettings toDomain() => AppSettings(
    readMode: _decode(_readModes, settings.readMode, AppSettings.defaults.readMode),
    titleButtonStyle: _decode(
      _buttonStyles,
      settings.titleButtonStyle,
      AppSettings.defaults.titleButtonStyle,
    ),
    themeMode: _decode(_themeModes, settings.themeMode, AppSettings.defaults.themeMode),
    colorScheme: _decode(_colorSchemes, settings.colorScheme, AppSettings.defaults.colorScheme),
    language: _decode(_languages, settings.language, AppSettings.defaults.language),
    isAdBlockerEnabled: settings.isAdBlockerEnabled,
    pluginHeaders: switch (jsonDecode(settings.pluginHeaders)) {
      null => null,
      final Map<String, dynamic> headers => Map<String, String>.from(headers),
      _ => throw const FormatException('Invalid plugin headers'),
    },
    adBlockerFilterSubscriptions: filterSubscriptionUrls
        .map((url) => AdBlockerFilterSubscription(url: url))
        .toList(),
  );
}

const Map<TitleReadMode, String> _readModes = {
  TitleReadMode.webView: 'webView',
  TitleReadMode.externalBrowser: 'externalBrowser',
};
const Map<TitleButtonStyle, String> _buttonStyles = {
  TitleButtonStyle.card: 'card',
  TitleButtonStyle.tile: 'tile',
};
const Map<AppThemeMode, String> _themeModes = {
  AppThemeMode.light: 'light',
  AppThemeMode.dark: 'dark',
  AppThemeMode.system: 'system',
};
const Map<AppLanguage, String> _languages = {
  AppLanguage.en: 'en',
  AppLanguage.ru: 'ru',
  AppLanguage.system: 'system',
};
const Map<AppColorScheme, String> _colorSchemes = {
  AppColorScheme.shadBlue: 'shadBlue',
  AppColorScheme.shadGreen: 'shadGreen',
  AppColorScheme.shadNeutral: 'shadNeutral',
  AppColorScheme.shadOrange: 'shadOrange',
  AppColorScheme.shadRed: 'shadRed',
  AppColorScheme.shadRose: 'shadRose',
  AppColorScheme.shadViolet: 'shadViolet',
  AppColorScheme.shadYellow: 'shadYellow',
};

T _decode<T>(Map<T, String> keys, String key, T fallback) {
  for (final entry in keys.entries) {
    if (entry.value == key) return entry.key;
  }
  return fallback;
}
