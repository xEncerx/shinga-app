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

  group('PluginSettingDefinition accepted values', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final options = [
      PluginSettingOption(value: 'red', label: label),
      PluginSettingOption(value: 'blue', label: label),
    ];

    for (final required in [false, true]) {
      final definitions = <PluginSettingDefinition>[
        TextPluginSettingDefinition(
          id: 'text',
          label: label,
          required: required,
          defaultValue: null,
        ),
        SecretPluginSettingDefinition(id: 'secret', label: label, required: required),
        BooleanPluginSettingDefinition(
          id: 'boolean',
          label: label,
          required: required,
          defaultValue: false,
        ),
        NumberPluginSettingDefinition(
          id: 'number',
          label: label,
          required: required,
          defaultValue: null,
        ),
        SelectPluginSettingDefinition(
          id: 'select',
          label: label,
          required: required,
          options: options,
          defaultValue: null,
        ),
        MultiSelectPluginSettingDefinition(
          id: 'multiSelect',
          label: label,
          required: required,
          options: options,
          defaultValue: null,
        ),
      ];
      // Independent type-policy corpus: columns follow the six definitions above.
      final cases = <(Object?, List<bool>)>[
        (null, [false, false, false, false, false, false]),
        ('', [true, true, false, false, false, false]),
        ('red', [true, true, false, false, true, false]),
        ('green', [true, true, false, false, false, false]),
        (true, [false, false, true, false, false, false]),
        (false, [false, false, true, false, false, false]),
        (0, [false, false, false, true, false, false]),
        (-1.25, [false, false, false, true, false, false]),
        (double.nan, [false, false, false, false, false, false]),
        (double.infinity, [false, false, false, false, false, false]),
        (double.negativeInfinity, [false, false, false, false, false, false]),
        (<String>[], [false, false, false, false, false, true]),
        (['blue', 'red'], [false, false, false, false, false, true]),
        (['red', 'red'], [false, false, false, false, false, false]),
        (['red', 'green'], [false, false, false, false, false, false]),
        (['red', 1], [false, false, false, false, false, false]),
        ({'red': true}, [false, false, false, false, false, false]),
      ];

      test('accepts only declared value shapes independently of required=$required', () {
        for (final (value, expected) in cases) {
          for (final (index, definition) in definitions.indexed) {
            expect(
              definition.acceptsValue(value),
              expected[index],
              reason: '${definition.id}: $value',
            );
          }
        }
      });

      test('does not normalize selections or invent declared defaults required=$required', () {
        final select = definitions[4] as SelectPluginSettingDefinition;
        final multi = definitions[5] as MultiSelectPluginSettingDefinition;
        final selected = ['blue', 'red'];
        expect(multi.acceptsValue(selected), isTrue);
        expect(selected, ['blue', 'red']);
        expect(select.defaultValue, isNull);
        expect(multi.defaultValue, isNull);
      });
    }
  });
}
