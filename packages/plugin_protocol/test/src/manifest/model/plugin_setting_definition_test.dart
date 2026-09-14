import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PluginSettingDefinition description limit', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Label'});

    test('accepts exactly 4000 grapheme clusters from direct construction', () {
      const combiningSequence = 'e\u0301';
      const familyEmoji = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      final description = LocalizedText({
        LocaleTag.tryParse('en')!: '${combiningSequence * 2000}${familyEmoji * 2000}',
      });

      final setting = TextPluginSettingDefinition(
        id: 'summary',
        label: label,
        required: false,
        defaultValue: null,
        description: description,
      );

      expect(setting.description, same(description));
    });

    test('rejects 4001 grapheme clusters from direct construction', () {
      const familyEmoji = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      final description = LocalizedText({
        LocaleTag.tryParse('en')!: familyEmoji * 4001,
      });

      expect(
        () => TextPluginSettingDefinition(
          id: 'summary',
          label: label,
          required: false,
          defaultValue: null,
          description: description,
        ),
        throwsArgumentError,
      );
    });
  });
}
