import 'dart:collection';
import 'dart:convert';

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

  test('constructors and parser match independently specified six-kind declarations', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final description = LocalizedText({LocaleTag.tryParse('en')!: 'Details'});
    final options = [
      PluginSettingOption(value: 'red', label: label),
      PluginSettingOption(value: 'blue', label: label),
    ];
    final direct = <PluginSettingDefinition>[
      TextPluginSettingDefinition(
        id: 'text',
        label: label,
        required: true,
        defaultValue: '',
        description: description,
      ),
      SecretPluginSettingDefinition(
        id: 'secret',
        label: label,
        required: true,
        description: description,
      ),
      BooleanPluginSettingDefinition(
        id: 'boolean',
        label: label,
        required: true,
        defaultValue: false,
        description: description,
      ),
      NumberPluginSettingDefinition(
        id: 'number',
        label: label,
        required: true,
        defaultValue: -1.25,
        description: description,
      ),
      SelectPluginSettingDefinition(
        id: 'select',
        label: label,
        required: true,
        options: options,
        defaultValue: 'blue',
        description: description,
      ),
      MultiSelectPluginSettingDefinition(
        id: 'multi',
        label: label,
        required: true,
        options: options,
        defaultValue: const ['blue', 'red'],
        description: description,
      ),
    ];
    final source = [
      {'id': 'text', 'type': 'text', 'defaultValue': ''},
      {'id': 'secret', 'type': 'secret'},
      {'id': 'boolean', 'type': 'boolean', 'defaultValue': false},
      {'id': 'number', 'type': 'num', 'defaultValue': -1.25},
      {
        'id': 'select',
        'type': 'select',
        'defaultValue': 'blue',
        'options': [
          {
            'value': 'red',
            'label': {'EN': 'Value'},
          },
          {
            'value': 'blue',
            'label': {'en': 'Value'},
          },
        ],
      },
      {
        'id': 'multi',
        'type': 'multiSelect',
        'defaultValue': ['blue', 'red'],
        'options': [
          {
            'value': 'red',
            'label': {'en': 'Value'},
          },
          {
            'value': 'blue',
            'label': {'EN': 'Value'},
          },
        ],
      },
    ];
    final parsed = const PluginManifestParser().parse(
      jsonEncode({
        'manifestVersion': 1,
        'id': 'dev.shinga.settings',
        'name': 'Settings',
        'version': '1.0.0',
        'pluginApiVersion': '>=1.0.0 <2.0.0',
        'entry': 'index.dart',
        'settings': [
          for (final item in source)
            {
              ...item,
              'required': true,
              'label': {'EN': 'Value'},
              'description': {'EN': 'Details'},
            },
        ],
      }),
    );
    expect(parsed.isSuccess, isTrue);
    expect(parsed.diagnostics, isEmpty);
    final expected = [
      {'id': 'text', 'kind': 'text', 'default': '', 'options': null},
      {'id': 'secret', 'kind': 'secret', 'default': null, 'options': null},
      {'id': 'boolean', 'kind': 'boolean', 'default': false, 'options': null},
      {'id': 'number', 'kind': 'num', 'default': -1.25, 'options': null},
      {
        'id': 'select',
        'kind': 'select',
        'default': 'blue',
        'options': ['red', 'blue'],
      },
      {
        'id': 'multi',
        'kind': 'multiSelect',
        'default': ['blue', 'red'],
        'options': ['red', 'blue'],
      },
    ];
    for (final definitions in [direct, parsed.manifest!.settings]) {
      for (final (index, definition) in definitions.indexed) {
        final declaredOptions = switch (definition) {
          SelectPluginSettingDefinition(:final options) => options,
          MultiSelectPluginSettingDefinition(:final options) => options,
          _ => null,
        };
        expect({
          'id': definition.id,
          'kind': definition.kind.id,
          'default': definition.declaredDefault,
          'options': declaredOptions?.map((option) => option.value).toList(),
        }, expected[index]);
        expect(definition.required, isTrue);
        expect(definition.label.values.map((key, value) => MapEntry(key.value, value)), {
          'en': 'Value',
        });
        expect(definition.description!.values.map((key, value) => MapEntry(key.value, value)), {
          'en': 'Details',
        });
      }
    }
  });

  test('selection declarations own their options and ordered defaults', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final options = [
      PluginSettingOption(value: 'red', label: label),
      PluginSettingOption(value: 'blue', label: label),
    ];
    final defaults = ['blue', 'red'];
    final single = SelectPluginSettingDefinition(
      id: 'single',
      label: label,
      required: false,
      options: options,
      defaultValue: 'red',
    );
    final multi = MultiSelectPluginSettingDefinition(
      id: 'multi',
      label: label,
      required: false,
      options: options,
      defaultValue: defaults,
    );
    options.clear();
    defaults.clear();
    expect(single.options.map((option) => option.value), ['red', 'blue']);
    expect(multi.defaultValue, ['blue', 'red']);
    expect(multi.acceptsValue(['red', 'blue']), isTrue);
    expect(multi.acceptsValue(['missing']), isFalse);
    expect(single.options.clear, throwsUnsupportedError);
    expect(multi.defaultValue!.clear, throwsUnsupportedError);
  });

  test('direct constructors reject invalid choices and non-finite defaults', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final red = PluginSettingOption(value: 'red', label: label);
    expect(() => PluginSettingOption(value: ' ', label: label), throwsArgumentError);
    expect(
      () => SelectPluginSettingDefinition(
        id: 'single',
        label: label,
        required: false,
        options: const [],
        defaultValue: null,
      ),
      throwsArgumentError,
    );
    expect(
      () => SelectPluginSettingDefinition(
        id: 'single',
        label: label,
        required: false,
        options: [red, red],
        defaultValue: null,
      ),
      throwsArgumentError,
    );
    expect(
      () => SelectPluginSettingDefinition(
        id: 'single',
        label: label,
        required: false,
        options: [red],
        defaultValue: 'missing',
      ),
      throwsArgumentError,
    );
    for (final values in [
      ['red', 'red'],
      ['missing'],
    ]) {
      expect(
        () => MultiSelectPluginSettingDefinition(
          id: 'multi',
          label: label,
          required: false,
          options: [red],
          defaultValue: values,
        ),
        throwsArgumentError,
      );
    }
    for (final value in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(
        () => NumberPluginSettingDefinition(
          id: 'number',
          label: label,
          required: false,
          defaultValue: value,
        ),
        throwsArgumentError,
      );
    }
  });

  test('normalization cannot finish an incomplete choice or rewrite a completed declaration', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final issues = <PluginSettingIssue>[];
    final owner = PluginSettingNormalizer(onIssue: issues.add);
    expect(() => owner.captureDefault(null), throwsStateError);
    owner.captureId('colors');
    expect(() => owner.captureId('replacement'), throwsStateError);
    owner
      ..captureDescription(null)
      ..captureKind(PluginSettingKind.multiSelect);
    expect(() => owner.captureDefault(['red']), throwsStateError);
    owner
      ..beginOptions(1)
      ..beginOption('red', 0);
    expect(() => owner.finish(label: label, required: false), throwsStateError);
    owner
      ..endOption(label)
      ..endOptions();
    final defaults = ['red'];
    owner.captureDefault(defaults);
    final setting = owner.finish(label: label, required: false)!;
    defaults.clear();
    expect(setting.id, 'colors');
    expect(setting.kind, PluginSettingKind.multiSelect);
    expect(setting.declaredDefault, ['red']);
    expect(setting.acceptsValue(['red']), isTrue);
    expect(issues, isEmpty);
    for (final rewrite in <void Function()>[
      () => owner.captureId('replacement'),
      () => owner.captureKind(PluginSettingKind.text),
      () => owner.beginOptions(0),
      owner.beginDefaults,
      () => owner.addDefault('blue', 0),
      () => owner.captureDefault(null),
      () {
        owner.finish(label: label, required: true);
      },
    ]) {
      expect(rewrite, throwsStateError);
    }
    expect(setting.required, isFalse);
    expect(setting.declaredDefault, ['red']);
  });

  test('failed normalization is consumed rather than reused as a successful declaration', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final issues = <PluginSettingIssue>[];
    final owner = PluginSettingNormalizer(onIssue: issues.add)
      ..captureId('number')
      ..captureDescription(null)
      ..captureKind(PluginSettingKind.number)
      ..captureDefault(double.infinity);
    expect(issues.map((issue) => issue.kind), [PluginSettingIssueKind.nonFiniteDefault]);
    expect(owner.finish(label: label, required: false), isNull);
    expect(() => owner.captureDefault(1), throwsStateError);
    expect(() => owner.finish(label: label, required: false), throwsStateError);
  });

  test(
    'unreadable options and interrupted collection capture cannot mint a partial declaration',
    () {
      final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
      final red = PluginSettingOption(value: 'red', label: label);
      final unreadable = PluginSettingNormalizer(onIssue: (_) {})
        ..captureId('colors')
        ..captureDescription(null)
        ..captureKind(PluginSettingKind.select)
        ..beginOptions(1)
        ..beginOption('red', 0)
        ..endOption(null)
        ..endOptions()
        ..captureDefault(null);
      expect(unreadable.finish(label: label, required: false), isNull);
      final interrupted = PluginSettingNormalizer(onIssue: (_) {})
        ..captureId('colors')
        ..captureDescription(null)
        ..captureKind(PluginSettingKind.select);
      expect(() => interrupted.captureOptions(_ExpandingOptions(red)), throwsArgumentError);
      interrupted
        ..endOptions()
        ..captureDefault('red');
      expect(interrupted.finish(label: label, required: false), isNull);
    },
  );

  test('selection constructors reject changing cardinality and own each default read', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Value'});
    final red = PluginSettingOption(value: 'red', label: label);
    final blue = PluginSettingOption(value: 'blue', label: label);
    expect(
      () => SelectPluginSettingDefinition(
        id: 'single',
        label: label,
        required: false,
        options: _ExpandingOptions(red),
        defaultValue: null,
      ),
      throwsArgumentError,
    );
    final multi = MultiSelectPluginSettingDefinition(
      id: 'multi',
      label: label,
      required: false,
      options: [red, blue],
      defaultValue: _ChangingDefault(),
    );
    expect(multi.defaultValue, ['red']);
    expect(multi.defaultValue!.clear, throwsUnsupportedError);
  });
}

final class _ExpandingOptions extends ListBase<PluginSettingOption> {
  _ExpandingOptions(this.option);
  final PluginSettingOption option;
  var _expanded = false;
  @override
  int get length => _expanded ? 2 : 1;
  @override
  set length(int value) => throw UnsupportedError('fixed fixture');
  @override
  PluginSettingOption operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    _expanded = true;
    return option;
  }

  @override
  void operator []=(int index, PluginSettingOption value) =>
      throw UnsupportedError('fixed fixture');
}

final class _ChangingDefault extends ListBase<String> {
  var _reads = 0;
  @override
  int get length => 1;
  @override
  set length(int value) => throw UnsupportedError('fixed fixture');
  @override
  String operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    return _reads++ == 0 ? 'red' : 'blue';
  }

  @override
  void operator []=(int index, String value) => throw UnsupportedError('fixed fixture');
}
