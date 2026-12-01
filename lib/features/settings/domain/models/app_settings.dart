import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:shinga/features/settings/domain/models/ad_blocker_filter_subscription.dart';
import 'package:shinga/features/settings/domain/models/app_color_scheme.dart';
import 'package:shinga/features/settings/domain/models/app_theme_mode.dart';
import 'package:shinga/features/settings/domain/models/language.dart';
import 'package:shinga/features/settings/domain/models/title_button_style.dart';
import 'package:shinga/features/settings/domain/models/title_read_mode.dart';

part 'app_settings.freezed.dart';

/// Application settings containing user preferences.
@Freezed(toStringOverride: false)
abstract class AppSettings with _$AppSettings {
  /// Creates an [AppSettings] instance.
  const factory AppSettings({
    /// The preferred reading mode for titles.
    required TitleReadMode readMode,

    /// The display style for title items.
    required TitleButtonStyle titleButtonStyle,

    /// The application theme mode.
    required AppThemeMode themeMode,

    /// The application color scheme.
    required AppColorScheme colorScheme,

    /// The application language.
    required AppLanguage language,

    required bool isAdBlockerEnabled,

    required List<AdBlockerFilterSubscription> adBlockerFilterSubscriptions,

    /// Complete host-wide plugin headers; null uses the built-in defaults.
    Map<String, String>? pluginHeaders,
  }) = _AppSettings;

  /// Default application settings.
  static const defaults = AppSettings(
    readMode: TitleReadMode.webView,
    titleButtonStyle: TitleButtonStyle.card,
    themeMode: AppThemeMode.system,
    colorScheme: AppColorScheme.shadBlue,
    language: AppLanguage.system,
    isAdBlockerEnabled: false,
    adBlockerFilterSubscriptions: [],
  );
}
