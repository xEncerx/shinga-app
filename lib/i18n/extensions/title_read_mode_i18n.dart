import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Chapter opening choices.
extension TitleReadModeX on TitleReadMode {
  /// Returns a concise option on compact cards.
  String i18n(Translations t, {bool compact = false}) {
    final valuesT = t.settings.reader.readMode.values;
    return switch (this) {
      TitleReadMode.webView => valuesT.webView,
      TitleReadMode.externalBrowser => compact ? valuesT.browser : valuesT.externalBrowser,
    };
  }
}
