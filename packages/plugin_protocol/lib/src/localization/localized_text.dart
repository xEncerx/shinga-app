import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/src/common/native_model_validation_error.dart';
import 'package:plugin_protocol/src/localization/locale_tag.dart';

part 'localized_text.g.dart';
part 'localized_text.native_graph.g.dart';

/// Text values indexed by normalized locale tags.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class LocalizedText {
  /// Creates localized text from non-empty values retained in an immutable copy.
  LocalizedText(Map<LocaleTag, String> values) {
    if (!hasValues(values.entries)) {
      throw NativeModelValidationError.value(values, 'values', 'must not be empty');
    }
    for (final entry in values.entries) {
      if (!hasNonBlankValue(entry.value)) {
        throw NativeModelValidationError.value(
          entry.value,
          'values[${entry.key}]',
          'must not be empty',
        );
      }
    }
    this.values = Map.unmodifiable(values);
  }

  /// Whether [values] can represent localized text.
  ///
  /// Keeps parser diagnostics and direct construction on the same non-empty policy.
  static bool hasValues(Iterable<MapEntry<Object?, Object?>> values) => values.isNotEmpty;

  /// Whether [value] can represent one localized text value.
  ///
  /// Keeps parser diagnostics and direct construction on the same blank-text policy.
  static bool hasNonBlankValue(String value) => value.trim().isNotEmpty;

  /// The localized values in declaration order.
  late final Map<LocaleTag, String> values;

  /// Selects text using exact, broader locale, English, and stable-first fallback.
  String resolve(LocaleTag locale) {
    final exact = values[locale];
    if (exact != null) return exact;

    if (locale.script != null && locale.region != null) {
      final languageScript = LocaleTag.tryParse('${locale.language}-${locale.script}');
      final languageScriptValue = values[languageScript];
      if (languageScriptValue != null) return languageScriptValue;
    }

    final languageValue = values[LocaleTag.tryParse(locale.language)];
    if (languageValue != null) return languageValue;

    final english = values[LocaleTag.tryParse('en')];
    if (english != null) return english;

    final locales = values.keys.toList()..sort((left, right) => left.value.compareTo(right.value));
    return values[locales.first]!;
  }
}
