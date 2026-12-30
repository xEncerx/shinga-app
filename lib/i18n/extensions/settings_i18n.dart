import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Theme choice labels.
extension AppThemeModeX on AppThemeMode {
  /// Localized theme mode.
  String i18n(Translations t) {
    final valuesT = t.settings.appearance.themeMode.values;
    return switch (this) {
      AppThemeMode.light => valuesT.light,
      AppThemeMode.dark => valuesT.dark,
      AppThemeMode.system => valuesT.system,
    };
  }
}

/// Accessible palette names.
extension AppColorSchemeX on AppColorScheme {
  /// Localized swatch label.
  String i18n(Translations t) {
    final colorsT = t.settings.appearance.colorScheme;
    return switch (this) {
      AppColorScheme.shadBlue => colorsT.blue,
      AppColorScheme.shadGreen => colorsT.green,
      AppColorScheme.shadNeutral => colorsT.neutral,
      AppColorScheme.shadOrange => colorsT.orange,
      AppColorScheme.shadRed => colorsT.red,
      AppColorScheme.shadRose => colorsT.rose,
      AppColorScheme.shadViolet => colorsT.violet,
      AppColorScheme.shadYellow => colorsT.yellow,
    };
  }
}

/// Title layout choices.
extension TitleButtonStyleX on TitleButtonStyle {
  /// Localized title layout.
  String i18n(Translations t) {
    final layoutT = t.settings.appearance.titleButtonStyle;
    return switch (this) {
      TitleButtonStyle.tile => layoutT.list,
      TitleButtonStyle.card => layoutT.grid,
    };
  }
}

/// Proxy mode choices.
extension NetworkProxyModeX on NetworkProxyMode {
  /// Localized proxy mode.
  String i18n(Translations t) {
    final networkT = t.settings.network;
    return switch (this) {
      NetworkProxyMode.direct => networkT.direct,
      NetworkProxyMode.system => networkT.system,
      NetworkProxyMode.custom => networkT.custom,
    };
  }
}
