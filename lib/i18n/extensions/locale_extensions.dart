import 'package:plugin_protocol/plugin_values.dart' show LocaleTag, LocalizedText;
import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/i18n/translations.g.dart';

/// An extension on [Translations] to get the current app language.
extension CurrentLanguage on Translations {
  /// Gets the current app language based on the current locale.
  AppLanguage get language => switch ($meta.locale) {
    AppLocale.en => AppLanguage.en,
    AppLocale.ru => AppLanguage.ru,
  };
}

/// An extension on [LocalizedText] to resolve the text for the current app language.
extension LocalizedTextX on LocalizedText {
  /// Resolves the localized text for the current app language.
  String resolveLocale(Translations translations) =>
      resolve(LocaleTag.tryParse(translations.$meta.locale.languageTag)!);
}
