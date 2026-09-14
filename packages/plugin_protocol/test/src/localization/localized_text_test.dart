import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('LocalizedText', () {
    test('keeps an immutable defensive copy of values', () {
      final locale = LocaleTag.tryParse('en')!;
      final source = <LocaleTag, String>{locale: 'English'};
      final localizedText = LocalizedText(source);

      source[locale] = 'Changed';

      expect(localizedText.values[locale], 'English');
      expect(() => localizedText.values[locale] = 'Changed', throwsUnsupportedError);
    });

    test('rejects empty maps and blank values', () {
      expect(() => LocalizedText(const {}), throwsArgumentError);
      expect(
        () => LocalizedText({LocaleTag.tryParse('en')!: '  '}),
        throwsArgumentError,
      );
    });

    test('resolves using the deterministic canonical fallback order', () {
      final text = LocalizedText({
        LocaleTag.tryParse('fr')!: 'French',
        LocaleTag.tryParse('en')!: 'English',
        LocaleTag.tryParse('zh')!: 'Chinese',
        LocaleTag.tryParse('zh-Hans')!: 'Simplified Chinese',
        LocaleTag.tryParse('zh-Hans-CN')!: 'China Simplified Chinese',
      });

      expect(text.resolve(LocaleTag.tryParse('zh-Hans-CN')!), 'China Simplified Chinese');
      expect(text.resolve(LocaleTag.tryParse('zh-Hans-SG')!), 'Simplified Chinese');
      expect(text.resolve(LocaleTag.tryParse('zh-Hant-TW')!), 'Chinese');
      expect(text.resolve(LocaleTag.tryParse('de-DE')!), 'English');
    });

    test('uses the sorted first locale when no English fallback exists', () {
      final text = LocalizedText({
        LocaleTag.tryParse('ru')!: 'Russian',
        LocaleTag.tryParse('fr')!: 'French',
      });

      expect(text.resolve(LocaleTag.tryParse('de')!), 'French');
    });
  });
}
