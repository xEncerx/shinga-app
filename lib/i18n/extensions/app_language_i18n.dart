import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Language picker labels.
extension AppLanguageX on AppLanguage {
  /// Names explicit languages in their own language.
  String i18n(Translations t) {
    final valuesT = t.settings.language.values;
    return switch (this) {
      AppLanguage.system => valuesT.system,
      AppLanguage.en => valuesT.en,
      AppLanguage.ru => valuesT.ru,
    };
  }
}
