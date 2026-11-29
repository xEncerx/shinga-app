import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Extension on [AppThemeMode] to resolve its localized string representation.
extension AppThemeModeI18n on AppThemeMode {
  /// Returns the localized string corresponding to this [AppThemeMode].
  String get i18n => switch (this) {
    AppThemeMode.light => t.settings.appearance.themeMode.values.light,
    AppThemeMode.dark => t.settings.appearance.themeMode.values.dark,
    AppThemeMode.system => t.settings.appearance.themeMode.values.system,
  };
}
