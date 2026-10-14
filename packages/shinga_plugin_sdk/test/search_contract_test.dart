import 'dart:collection';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  test('integer domains and unilateral ranges preserve native and raw selection semantics', () {
    final integer = RangeField(id: 'r', label: _label, min: 0, max: 10, integerOnly: true);
    final number = NumberField(id: 'n', label: _label, min: 0, max: 10, integerOnly: true);
    for (final selected in [
      RangeValue(min: 0.0),
      RangeValue(max: 10.0),
      RangeValue(min: 0, max: 10),
    ]) {
      SearchSchemaValidator.validateValue(integer, selected);
      final wire = SourceApiV1Codec.encodeSearchRequest(
        SourceSearchRequest(values: {'r': selected}),
      );
      final decoded = SourceApiV1Codec.decodeSearchRequest(wire).values['r']! as RangeValue;
      expect([decoded.min, decoded.max], [selected.min, selected.max]);
      final entry = (wire['values']! as Map)['r']! as Map;
      expect(entry.containsKey('min'), selected.min != null);
      expect(entry.containsKey('max'), selected.max != null);
    }
    expect(integer.read(SourceSearchRequest()), isNull);
    SearchSchemaValidator.validateValue(number, NumberValue(0.0));
    for (final selected in [RangeValue(min: 0.5), RangeValue(max: 11), RangeValue(min: -1)]) {
      expect(
        () => SearchSchemaValidator.validateValue(integer, selected),
        throwsA(isA<SearchSelectionException>()),
      );
    }
    expect(
      () => SearchSchemaValidator.validateValue(number, NumberValue(0.5)),
      throwsA(isA<SearchSelectionException>()),
    );
    for (final bound in [0.5, double.nan, double.infinity, 9007199254740992.0]) {
      expect(
        () => RangeField(id: 'r', label: _label, min: bound, integerOnly: true),
        throwsArgumentError,
      );
      expect(
        () => NumberField(id: 'n', label: _label, max: bound, integerOnly: true),
        throwsArgumentError,
      );
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(
          _rawSchema([
            {
              'id': 'r',
              'label': {'en': 'R'},
              'kind': 'range',
              'integerOnly': true,
              'min': bound,
            },
          ]),
        ),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    for (final field in [
      {
        'id': 'r',
        'label': {'en': 'R'},
        'kind': 'range',
        'integerOnly': true,
        'defaultValue': {'kind': 'range', 'max': 0.5},
      },
      {
        'id': 'n',
        'label': {'en': 'N'},
        'kind': 'number',
        'integerOnly': true,
        'defaultValue': {'kind': 'number', 'value': 0.5},
      },
    ]) {
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(_rawSchema([field])),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    expect(RangeValue.new, throwsArgumentError);
    final fractional = RangeField(id: 'r', label: _label, min: 0, max: 10);
    SearchSchemaValidator.validateValue(fractional, RangeValue(min: 1.5));
    SearchSchemaValidator.validateValue(NumberField(id: 'n', label: _label), NumberValue(1.5));
    final normalized = SourceApiV1Codec.canonicalizeMethodParams('search', {
      'values': {
        'r': {'kind': 'range', 'min': null, 'max': 0.0},
      },
    });
    expect(normalized, {
      'values': {
        'r': {'kind': 'range', 'max': 0.0},
      },
    });
    for (final range in [
      {'kind': 'range'},
      {'kind': 'range', 'min': null, 'max': null},
      {'kind': 'range', 'min': 2, 'max': 1},
      {'kind': 'range', 'min': double.nan},
      {'kind': 'range', 'max': double.infinity},
      {'kind': 'range', 'min': 9007199254740992.0},
    ]) {
      expect(
        () => SourceApiV1Codec.decodeSearchRequest({
          'values': {'r': range},
        }),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
  });

  test('declared matching defaults must agree while supported active modes may differ', () {
    final options = [ChoiceOption.local(id: 'a', label: _label)];
    final selected = MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['a']);
    expect(
      () => MultiChoiceField(
        id: 'm',
        label: _label,
        options: options,
        defaultPositiveMode: PositiveMatchMode.all,
        positiveModes: [PositiveMatchMode.all, PositiveMatchMode.any],
        defaultValue: selected,
      ),
      throwsArgumentError,
    );
    final field = MultiChoiceField(
      id: 'm',
      label: _label,
      options: options,
      defaultPositiveMode: PositiveMatchMode.all,
      positiveModes: [PositiveMatchMode.all, PositiveMatchMode.any],
      defaultValue: MultiChoiceValue(positiveMode: PositiveMatchMode.all, included: ['a']),
    );
    expect(field.read(SourceSearchRequest()), isNull);
    expect(
      field.read(SourceSearchRequest(values: {'m': selected}))!.positiveMode,
      PositiveMatchMode.any,
    );
    final conflicting = {
      'id': 'm',
      'label': {'en': 'M'},
      'kind': 'multiChoice',
      'options': [
        {
          'id': 'a',
          'label': {'en': 'A'},
        },
      ],
      'defaultPositiveMode': 'all',
      'positiveModes': ['all', 'any'],
      'defaultValue': {
        'kind': 'multiChoice',
        'positiveMode': 'any',
        'included': ['a'],
        'excluded': <String>[],
      },
    };
    expect(
      () => SourceApiV1Codec.decodeSearchSchema(_rawSchema([conflicting])),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });
  test('selection owns explicit matching; declarations only initialize and constrain', () {
    final label = _label;
    final modes = [PositiveMatchMode.all, PositiveMatchMode.any];
    final field = MultiChoiceField(
      id: 'tags',
      label: label,
      options: [ChoiceOption.local(id: 'a', label: label)],
      defaultPositiveMode: PositiveMatchMode.all,
      positiveModes: modes,
      allowExclusion: true,
    );
    modes.clear();
    final selected = MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['a']);
    final request = SourceSearchRequest(values: {'tags': selected});
    expect(field.read(request)!.positiveMode, PositiveMatchMode.any);
    expect(field.read(SourceSearchRequest()), isNull);
    expect(field.positiveModes, [PositiveMatchMode.all, PositiveMatchMode.any]);
    final wire = SourceApiV1Codec.encodeSearchRequest(request);
    expect((wire['values']! as Map)['tags'], {
      'kind': 'multiChoice',
      'positiveMode': 'any',
      'included': ['a'],
      'excluded': <String>[],
    });
    expect(
      (SourceApiV1Codec.decodeSearchRequest(wire).values['tags']! as MultiChoiceValue).positiveMode,
      PositiveMatchMode.any,
    );
    final fixed = MultiChoiceField(
      id: 'fixed',
      label: label,
      options: field.options,
      defaultPositiveMode: PositiveMatchMode.all,
    );
    expect(
      () => SearchSchemaValidator.validateValue(fixed, selected),
      throwsA(
        isA<SearchSelectionException>().having(
          (error) => error.reason,
          'mode',
          SearchSelectionReason.unsupportedPositiveMode,
        ),
      ),
    );
    expect(
      () => MultiChoiceField(
        id: 'bad',
        label: label,
        options: field.options,
        defaultPositiveMode: PositiveMatchMode.all,
        positiveModes: [PositiveMatchMode.any],
      ),
      throwsArgumentError,
    );
    expect(
      () => MultiChoiceField(
        id: 'bad',
        label: label,
        options: field.options,
        defaultPositiveMode: PositiveMatchMode.all,
        defaultValue: selected,
      ),
      throwsArgumentError,
    );
    final schema = SourceSearchSchema(
      sections: [
        SearchSection(id: 's', label: label, kind: SearchSectionKind.basic, fields: [field]),
      ],
    );
    final decoded = SourceApiV1Codec.decodeSearchSchema(
      SourceApiV1Codec.encodeSearchSchema(schema),
    );
    final decodedField = decoded.sections.single.fields.single as MultiChoiceField;
    expect(decodedField.defaultPositiveMode, PositiveMatchMode.all);
    expect(decodedField.positiveModes, field.positiveModes);
    expect(
      () => SourceApiV1Codec.decodeSearchRequest({
        'values': {
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'future',
            'included': <String>[],
            'excluded': <String>[],
          },
        },
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(
      () => SourceApiV1Codec.decodeSearchRequest({
        'values': {
          'tags': {'kind': 'multiChoice', 'included': <String>[], 'excluded': <String>[]},
        },
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });
  test('query-only never inherits valid local defaults or a sort', () {
    final schema = _schema();
    final request = SourceSearchRequest(query: 'title');
    SearchSchemaValidator.validateRequest(schema, request);
    expect(SourceApiV1Codec.encodeSearchRequest(request), {
      'query': 'title',
      'values': <Object, Object>{},
    });
    final explicit = SourceSearchRequest(
      values: {
        'number': NumberValue(0),
        'boolean': const BooleanValue(false),
        'text': const TextValue(''),
      },
    );
    SearchSchemaValidator.validateRequest(schema, explicit);
    final decoded = SourceApiV1Codec.decodeSearchRequest({
      'values': {
        'number': {'kind': 'number', 'value': 0},
        'boolean': {'kind': 'boolean', 'value': false},
        'text': {'kind': 'text', 'value': ''},
      },
    });
    expect((decoded.values['number']! as NumberValue).value, 0);
    expect((decoded.values['boolean']! as BooleanValue).value, isFalse);
    expect((decoded.values['text']! as TextValue).value, '');
    expect(decoded.values.containsKey('range'), isFalse);
  });

  test('schema-aware validation rejects active unknown selections and unsupported sorts', () {
    final schema = _schema();
    final cases = <(SourceSearchRequest, SearchSelectionReason, String?, String?, String?)>[
      (
        SourceSearchRequest(values: {'missing': const TextValue('x')}),
        SearchSelectionReason.unknownField,
        'missing',
        null,
        null,
      ),
      (
        SourceSearchRequest(values: {'text': NumberValue(1)}),
        SearchSelectionReason.wrongType,
        'text',
        null,
        null,
      ),
      (
        SourceSearchRequest(values: {'single': SingleChoiceValue('missing')}),
        SearchSelectionReason.unknownOption,
        'single',
        'missing',
        null,
      ),
      (
        SourceSearchRequest(
          values: {
            'multi': MultiChoiceValue(positiveMode: PositiveMatchMode.all, included: ['missing']),
          },
        ),
        SearchSelectionReason.unknownOption,
        'multi',
        'missing',
        null,
      ),
      (
        SourceSearchRequest(
          values: {
            'multi': MultiChoiceValue(positiveMode: PositiveMatchMode.all, excluded: ['a']),
          },
        ),
        SearchSelectionReason.exclusionDisabled,
        'multi',
        null,
        null,
      ),
      (
        SourceSearchRequest(values: {'number': NumberValue(-1)}),
        SearchSelectionReason.outOfBounds,
        'number',
        null,
        null,
      ),
      (
        SourceSearchRequest(values: {'range': RangeValue(min: 0, max: 11)}),
        SearchSelectionReason.outOfBounds,
        'range',
        null,
        null,
      ),
      (
        SourceSearchRequest(
          sort: SourceSortSelection(id: 'missing', direction: SourceSortDirection.ascending),
        ),
        SearchSelectionReason.unknownSort,
        null,
        null,
        'missing',
      ),
      (
        SourceSearchRequest(
          sort: SourceSortSelection(id: 'local', direction: SourceSortDirection.descending),
        ),
        SearchSelectionReason.unsupportedDirection,
        null,
        null,
        'local',
      ),
    ];
    for (final entry in cases) {
      expect(
        () => SearchSchemaValidator.validateRequest(schema, entry.$1),
        throwsA(
          isA<SearchSelectionException>()
              .having((error) => error.reason, 'reason', entry.$2)
              .having((error) => error.fieldId, 'field', entry.$3)
              .having((error) => error.optionId, 'option', entry.$4)
              .having((error) => error.sortId, 'sort', entry.$5),
        ),
      );
    }
    SearchSchemaValidator.validateRequest(
      schema,
      SourceSearchRequest(
        values: {
          'single': SingleChoiceValue('b'),
          'multi': MultiChoiceValue(positiveMode: PositiveMatchMode.all),
          'range': RangeValue(min: 0, max: 10),
        },
        sort: SourceSortSelection(id: 'local', direction: SourceSortDirection.ascending),
      ),
    );
  });

  test('invalid defaults fail as declarations, including unknown and disabled exclusions', () {
    final options = [ChoiceOption.local(id: 'a', label: _label)];
    expect(
      () => NumberField(id: 'n', label: _label, min: 1, defaultValue: NumberValue(0)),
      throwsArgumentError,
    );
    expect(
      () => RangeField(id: 'r', label: _label, max: 10, defaultValue: RangeValue(min: 0, max: 11)),
      throwsArgumentError,
    );
    expect(
      () => SingleChoiceField(
        id: 's',
        label: _label,
        options: options,
        defaultValue: SingleChoiceValue('b'),
      ),
      throwsArgumentError,
    );
    expect(
      () => MultiChoiceField(
        id: 'm',
        label: _label,
        options: options,
        defaultPositiveMode: PositiveMatchMode.any,
        defaultValue: MultiChoiceValue(positiveMode: PositiveMatchMode.any, excluded: ['a']),
      ),
      throwsArgumentError,
    );
    final field = MultiChoiceField(
      id: 'm',
      label: _label,
      options: options,
      defaultPositiveMode: PositiveMatchMode.any,
      allowExclusion: true,
      defaultValue: MultiChoiceValue(positiveMode: PositiveMatchMode.any, excluded: ['a']),
    );
    expect(field.defaultValue!.excluded, ['a']);
    for (final defaultValue in [
      {'kind': 'number', 'value': -1},
      {'kind': 'boolean', 'value': false},
      null,
    ]) {
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(
          _rawSchema([
            {
              'id': 'n',
              'label': {'en': 'N'},
              'kind': 'number',
              'min': 0,
              'defaultValue': defaultValue,
            },
          ]),
        ),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
  });

  test('choice sets reject duplicates, intersections and unsafe closed endpoints', () {
    for (final make in <void Function()>[
      () => MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['a', 'a']),
      () => MultiChoiceValue(positiveMode: PositiveMatchMode.any, excluded: ['a', 'a']),
      () => MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['a'], excluded: ['a']),
      () => RangeValue(min: 2, max: 1),
      () => RangeValue(min: double.negativeInfinity, max: 1),
      () => RangeValue(min: 0, max: double.nan),
      () => RangeValue(min: 0, max: 9007199254740992),
      () => NumberValue(9007199254740992),
      () => NumberField(id: 'n', label: _label, min: double.infinity),
      () => RangeField(id: 'r', label: _label, min: 2, max: 1),
    ]) {
      expect(make, throwsArgumentError);
    }
    final upper = NumberField(id: 'n', label: _label, max: 0);
    SearchSchemaValidator.validateValue(upper, NumberValue(-9007199254740991));
    SearchSchemaValidator.validateValue(upper, NumberValue(0));
    final lower = RangeField(id: 'r', label: _label, min: 0);
    SearchSchemaValidator.validateValue(lower, RangeValue(min: 0, max: 9007199254740991));
    expect(
      () => SearchSchemaValidator.validateValue(lower, RangeValue(min: -1, max: 1)),
      throwsA(
        isA<SearchSelectionException>().having(
          (error) => error.reason,
          'reason',
          SearchSelectionReason.outOfBounds,
        ),
      ),
    );
  });

  test('canonical option references are strict in every family, unlike title metadata', () {
    for (final family in ['genre', 'category', 'status', 'type']) {
      expect(
        () => SourceApiV1Codec.canonicalizeMethodResult(
          'getSearchSchema',
          _rawSchema([
            {
              'id': 's',
              'label': {'en': 'S'},
              'kind': 'singleChoice',
              'options': [
                {
                  'id': 'local',
                  'canonical': {'family': family, 'id': 'not-a-canonical-id'},
                },
              ],
            },
          ]),
        ),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'canonical.unknown',
          ),
        ),
      );
    }
    for (final option in [
      {'id': 'a'},
      {
        'id': 'a',
        'label': {'en': 'Override'},
        'canonical': {'family': 'genre', 'id': 'action'},
      },
      {
        'id': 'a',
        'canonical': {
          'family': 'genre',
          'id': 'action',
          'label': {'en': 'Override'},
        },
      },
      {
        'id': 'a',
        'canonical': {'family': 'unknown', 'id': 'action'},
      },
    ]) {
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(
          _rawSchema([
            {
              'id': 's',
              'label': {'en': 'S'},
              'kind': 'singleChoice',
              'options': [option],
            },
          ]),
        ),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    final mixed = SourceApiV1Codec.decodeSearchSchema(
      _rawSchema([
        {
          'id': 's',
          'label': {'en': 'S'},
          'kind': 'singleChoice',
          'options': [
            {
              'id': 'local-action',
              'canonical': {'family': 'genre', 'id': 'action'},
            },
            {
              'id': 'staff',
              'label': {'en': 'Staff'},
            },
          ],
        },
      ]),
    );
    final options = (mixed.sections.single.fields.single as SingleChoiceField).options;
    expect((options.first.canonical! as GenreOptionReference).value, TitleGenre.action);
    expect(options.first.label, isNull);
    expect(options.last.label!.resolve(LocaleTag.tryParse('en')!), 'Staff');
    expect(
      () => SearchSchemaValidator.validateRequest(
        mixed,
        SourceSearchRequest(values: {'s': SingleChoiceValue('action')}),
      ),
      throwsA(
        isA<SearchSelectionException>().having(
          (error) => error.reason,
          'reason',
          SearchSelectionReason.unknownOption,
        ),
      ),
    );
    SearchSchemaValidator.validateRequest(
      mixed,
      SourceSearchRequest(values: {'s': SingleChoiceValue('local-action')}),
    );
  });

  test('field identity is schema-global but options remain field-local', () {
    final first = _section('first', [TextField(id: 'same', label: _label)]);
    expect(
      () => SourceSearchSchema(
        sections: [
          first,
          _section('second', [BooleanField(id: 'same', label: _label)]),
        ],
      ),
      throwsArgumentError,
    );
    expect(() => SourceSearchSchema(sections: [first, first]), throwsArgumentError);
    expect(() => SingleChoiceField(id: 's', label: _label, options: []), throwsArgumentError);
    expect(
      () => SingleChoiceField(
        id: 's',
        label: _label,
        options: [
          ChoiceOption.local(id: 'a', label: _label),
          ChoiceOption.local(id: 'a', label: _label),
        ],
      ),
      throwsArgumentError,
    );
    final valid = SourceSearchSchema(
      sections: [
        _section('empty', []),
        _section('fields', [
          SingleChoiceField(
            id: 'one',
            label: _label,
            options: [ChoiceOption.local(id: 'a', label: _label)],
          ),
          SingleChoiceField(
            id: 'two',
            label: _label,
            options: [ChoiceOption.local(id: 'a', label: _label)],
          ),
        ]),
      ],
    );
    expect(SourceApiV1Codec.encodeSearchSchema(valid)['sections'], [
      {
        'id': 'empty',
        'label': {'en': 'Label'},
        'kind': 'basic',
        'fields': <Object>[],
      },
      {
        'id': 'fields',
        'label': {'en': 'Label'},
        'kind': 'basic',
        'fields': [
          {
            'id': 'one',
            'label': {'en': 'Label'},
            'kind': 'singleChoice',
            'options': [
              {
                'id': 'a',
                'label': {'en': 'Label'},
              },
            ],
          },
          {
            'id': 'two',
            'label': {'en': 'Label'},
            'kind': 'singleChoice',
            'options': [
              {
                'id': 'a',
                'label': {'en': 'Label'},
              },
            ],
          },
        ],
      },
    ]);
  });

  test('exact semantic ceilings are accepted and one-over rejected', () {
    final fields = [for (var i = 0; i < 64; i++) TextField(id: 'f$i', label: _label)];
    final sections = [
      for (var i = 0; i < 64; i++) _section('s$i', [fields[i]]),
    ];
    final schema = SourceSearchSchema(sections: sections);
    final independentSchema = <String, Object?>{
      'sections': [
        for (var i = 0; i < 64; i++)
          {
            'id': 's$i',
            'label': {'en': 'Label'},
            'kind': 'basic',
            'fields': [
              {
                'id': 'f$i',
                'label': {'en': 'Label'},
                'kind': 'text',
              },
            ],
          },
      ],
      'sorts': [],
    };
    expect(SourceApiV1Codec.encodeSearchSchema(schema), independentSchema);
    final decoded = SourceApiV1Codec.decodeSearchSchema(independentSchema);
    expect(decoded.sections.last.id, 's63');
    expect(decoded.sections.last.fields.single.id, 'f63');
    expect(
      () => SourceSearchSchema(sections: [...sections, _section('extra', [])]),
      throwsArgumentError,
    );
    expect(
      () => SourceSearchSchema(
        sections: [
          _section('a', fields.take(32).toList()),
          _section('b', [...fields.skip(32), TextField(id: 'extra', label: _label)]),
        ],
      ),
      throwsArgumentError,
    );
    final selections = {for (var i = 0; i < 64; i++) 'f$i': const TextValue('selected')};
    SearchSchemaValidator.validateRequest(schema, SourceSearchRequest(values: selections));
    expect(
      () => SourceSearchRequest(values: {...selections, 'extra': const TextValue('x')}),
      throwsArgumentError,
    );
    final options = [for (var i = 0; i < 1000; i++) ChoiceOption.local(id: 'o$i', label: _label)];
    final field = MultiChoiceField(
      id: 'm',
      label: _label,
      options: options,
      allowExclusion: true,
      defaultPositiveMode: PositiveMatchMode.any,
    );
    final value = MultiChoiceValue(
      positiveMode: PositiveMatchMode.any,
      included: [for (var i = 0; i < 500; i++) 'o$i'],
      excluded: [for (var i = 500; i < 1000; i++) 'o$i'],
    );
    SearchSchemaValidator.validateValue(field, value);
    expect(
      SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(values: {'m': value}))['values'],
      {
        'm': {
          'kind': 'multiChoice',
          'positiveMode': 'any',
          'included': value.included,
          'excluded': value.excluded,
        },
      },
    );
    expect(
      () => MultiChoiceValue(
        positiveMode: PositiveMatchMode.any,
        included: value.included,
        excluded: [...value.excluded, 'extra'],
      ),
      throwsArgumentError,
    );
    expect(
      () => SingleChoiceField(
        id: 's',
        label: _label,
        options: [
          ...options,
          ChoiceOption.local(id: 'extra', label: _label),
        ],
      ),
      throwsArgumentError,
    );
    final sorts = [
      for (var i = 0; i < 1000; i++)
        SortDefinition(id: 'sort$i', label: _label, directions: [SourceSortDirection.ascending]),
    ];
    final sorted = SourceSearchSchema(sorts: sorts);
    SearchSchemaValidator.validateRequest(
      sorted,
      SourceSearchRequest(
        sort: SourceSortSelection(id: 'sort999', direction: SourceSortDirection.ascending),
      ),
    );
    expect((SourceApiV1Codec.encodeSearchSchema(sorted)['sorts']! as List<Object?>).last, {
      'id': 'sort999',
      'label': {'en': 'Label'},
      'directions': ['ascending'],
    });
    expect(
      () => SourceSearchSchema(
        sorts: [
          ...sorts,
          SortDefinition(id: 'extra', label: _label, directions: [SourceSortDirection.ascending]),
        ],
      ),
      throwsArgumentError,
    );
  });

  test(
    'capture pins cardinality before changing collection accessors can evade aggregate limits',
    () {
      final fields = _ChangingCardinality(32, 33);
      final raw = {
        'sections': [
          _rawSection('a', [for (var i = 0; i < 32; i++) _rawText('f$i')]),
          _rawSection('b', fields),
        ],
        'sorts': <Object>[],
      };
      expect(
        () => SourceApiV1Codec.canonicalizeMethodResult('getSearchSchema', raw),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.json.collection_mutated',
          ),
        ),
      );
      expect(fields.captureReads, 0);
      final excluded = _ChangingCardinality(128, 129);
      expect(
        () => SourceApiV1Codec.canonicalizeMethodParams('search', {
          'values': {
            'm': {
              'kind': 'multiChoice',
              'positiveMode': 'any',
              'included': [for (var i = 0; i < 128; i++) 'o$i'],
              'excluded': excluded,
            },
          },
        }),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.json.collection_mutated',
          ),
        ),
      );
      expect(excluded.captureReads, 0);
    },
  );

  test('completed declarations and selections own immutable ordered snapshots', () {
    final options = [
      ChoiceOption.local(id: 'a', label: _label),
      ChoiceOption.local(id: 'b', label: _label),
    ];
    final included = ['a'];
    final excluded = ['b'];
    final value = MultiChoiceValue(
      positiveMode: PositiveMatchMode.all,
      included: included,
      excluded: excluded,
    );
    final multi = MultiChoiceField(
      id: 'multi',
      label: _label,
      options: options,
      defaultPositiveMode: PositiveMatchMode.all,
      allowExclusion: true,
    );
    final fields = <SearchField>[multi, TextField(id: 'text', label: _label)];
    final section = _section('section', fields);
    final sections = [section];
    final directions = [SourceSortDirection.ascending];
    final sort = SortDefinition(id: 'order', label: _label, directions: directions);
    final sorts = [sort];
    final schema = SourceSearchSchema(sections: sections, sorts: sorts);
    final values = <String, SearchValue>{multi.id: value};
    final opaqueItems = <Object?>[1];
    final opaque = <String, Object?>{'page': opaqueItems};
    final request = SourceSearchRequest(
      values: values,
      continuation: opaque,
      sort: SourceSortSelection(id: sort.id, direction: SourceSortDirection.ascending),
    );
    final result = SourceSearchResult(items: [], nextContinuation: opaque);
    options.clear();
    included.clear();
    excluded.clear();
    fields.clear();
    sections.clear();
    directions.clear();
    sorts.clear();
    values.clear();
    opaqueItems.add(2);
    opaque['late'] = true;
    for (var i = 0; i < 3; i++) {
      SearchSchemaValidator.validateRequest(schema, request);
      expect(multi.read(request)!.included, ['a']);
      expect(multi.read(request)!.excluded, ['b']);
    }
    expect(schema.sections.single.fields.map((field) => field.id), ['multi', 'text']);
    expect(multi.options.map((option) => option.id), ['a', 'b']);
    expect(sort.directions, [SourceSortDirection.ascending]);
    expect(request.continuation, {
      'page': [1],
    });
    expect(result.nextContinuation, {
      'page': [1],
    });
    for (final mutate in <void Function()>[
      schema.sections.clear,
      section.fields.clear,
      schema.sorts.clear,
      sort.directions.clear,
      multi.options.clear,
      value.included.clear,
      value.excluded.clear,
      request.values.clear,
      () => (request.continuation! as Map<String, Object?>).clear(),
      () => ((request.continuation! as Map<String, Object?>)['page']! as List<Object?>).clear(),
      () => (result.nextContinuation! as Map<String, Object?>).clear(),
    ]) {
      expect(mutate, throwsUnsupportedError);
    }
  });

  test('concrete accessors preserve all six variants, unset and wrong-kind failures', () {
    final text = TextField(id: 't', label: _label);
    final number = NumberField(id: 'n', label: _label, min: 0);
    final boolean = BooleanField(id: 'b', label: _label);
    final single = SingleChoiceField(
      id: 's',
      label: _label,
      options: [ChoiceOption.local(id: 'a', label: _label)],
    );
    final multi = MultiChoiceField(
      id: 'm',
      label: _label,
      options: [ChoiceOption.local(id: 'a', label: _label)],
      defaultPositiveMode: PositiveMatchMode.any,
    );
    final range = RangeField(id: 'r', label: _label, min: 0, max: 1);
    final request = SourceSearchRequest(
      values: {
        text.id: const TextValue(''),
        number.id: NumberValue(0),
        boolean.id: const BooleanValue(false),
        single.id: SingleChoiceValue('a'),
        multi.id: MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['a']),
        range.id: RangeValue(min: 0, max: 1),
      },
    );
    expect(text.read(request)!.value, '');
    expect(number.read(request)!.value, 0);
    expect(boolean.read(request)!.value, false);
    expect(single.read(request)!.optionId, 'a');
    expect(multi.read(request)!.included, ['a']);
    expect([range.read(request)!.min, range.read(request)!.max], [0, 1]);
    final unset = SourceSearchRequest();
    expect([
      text.read(unset),
      number.read(unset),
      boolean.read(unset),
      single.read(unset),
      multi.read(unset),
      range.read(unset),
    ], everyElement(isNull));
    expect(
      () => number.read(SourceSearchRequest(values: {number.id: const BooleanValue(false)})),
      throwsA(
        isA<SearchSelectionException>()
            .having((error) => error.reason, 'reason', SearchSelectionReason.wrongType)
            .having((error) => error.fieldId, 'field', number.id),
      ),
    );
    SearchSchemaValidator.validateValue(text, TextValue('é' * 2048));
    expect(
      () => SearchSchemaValidator.validateValue(text, TextValue('é' * 2049)),
      throwsA(
        isA<SearchSelectionException>()
            .having((error) => error.reason, 'reason', SearchSelectionReason.textTooLong)
            .having((error) => error.fieldId, 'field', text.id),
      ),
    );
    expect(
      () => TextField(id: 'invalid-default', label: _label, defaultValue: TextValue('é' * 2049)),
      throwsArgumentError,
    );
  });

  test('typed capture rejects oversized or growing collections without unbounded reads', () {
    final sections = _UnreadableTypedList<SearchSection>(65);
    final fields = _UnreadableTypedList<SearchField>(65);
    final sorts = _UnreadableTypedList<SortDefinition>(1001);
    final options = _UnreadableTypedList<ChoiceOption>(1001);
    final directions = _UnreadableTypedList<SourceSortDirection>(3);
    final included = _UnreadableTypedList<String>(501);
    final excluded = _UnreadableTypedList<String>(500);
    for (final make in <void Function()>[
      () => SourceSearchSchema(sections: sections),
      () => _section('s', fields),
      () => SourceSearchSchema(sorts: sorts),
      () => SingleChoiceField(id: 's', label: _label, options: options),
      () => SortDefinition(id: 's', label: _label, directions: directions),
      () => MultiChoiceValue(
        positiveMode: PositiveMatchMode.any,
        included: included,
        excluded: excluded,
      ),
    ]) {
      expect(make, throwsArgumentError);
    }
    expect([
      sections.reads,
      fields.reads,
      sorts.reads,
      options.reads,
      directions.reads,
      included.reads,
      excluded.reads,
    ], everyElement(0));
    final growing = _GrowingTypedList<String>('a');
    expect(
      () => MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: growing),
      throwsArgumentError,
    );
    expect(growing.reads, 1);
    expect(() => TextField(id: 'a' * 129, label: _label), throwsArgumentError);
    expect(TextField(id: 'é' * 64, label: _label).id, 'é' * 64);
    final oversizedValues = _UnreadableMap();
    expect(
      () => SourceSearchRequest(values: oversizedValues.cast<String, SearchValue>()),
      throwsArgumentError,
    );
    expect(oversizedValues.keyReads, 0);
    expect(() => TextField(id: 'é' * 65, label: _label), throwsArgumentError);
    expect(() => SourceSearchRequest(values: {'t': TextValue('a' * 4097)}), throwsArgumentError);
  });

  test('opaque continuation keys do not acquire choice semantics', () {
    final continuation = {
      'included': [for (var i = 0; i < 300; i++) i],
      'excluded': [for (var i = 0; i < 300; i++) i],
    };
    final canonical =
        SourceApiV1Codec.canonicalizeMethodParams('search', {
              'values': <Object, Object>{},
              'continuation': continuation,
            })!
            as Map<String, Object?>;
    expect(canonical['continuation'], continuation);
  });

  test('oversized semantic containers reject before their first item or key read', () {
    final sections = _UnreadableList(65);
    final fields = _UnreadableList(65);
    final options = _UnreadableList(1001);
    final sorts = _UnreadableList(1001);
    final included = _UnreadableList(501);
    final excluded = _UnreadableList(500);
    final entries = _UnreadableMap();
    for (final raw in <Map<String, Object?>>[
      {'sections': sections, 'sorts': []},
      _rawSchema(fields),
      _rawSchema([
        {
          'id': 's',
          'label': {'en': 'S'},
          'kind': 'singleChoice',
          'options': options,
        },
      ]),
      {'sections': [], 'sorts': sorts},
    ]) {
      expect(
        () => SourceApiV1Codec.canonicalizeMethodResult('getSearchSchema', raw),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {'values': entries}),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'values': {
          'm': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': included,
            'excluded': excluded,
          },
        },
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    for (final list in [sections, fields, options, sorts, included, excluded]) {
      expect(list.reads, 0);
    }
    expect(entries.keyReads, 0);
  });

  test('closed declarations reject inapplicable controls and preserve localized bounds', () {
    for (final extra in [
      'required',
      'step',
      'units',
      'minChoices',
      'maxChoices',
      'options',
      'min',
      'max',
    ]) {
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(
          _rawSchema([
            {..._rawText('f'), extra: 1},
          ]),
        ),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    for (final label in <Map<String, Object?>>[
      {'en-US': 'A', 'en-us': 'B'},
      {for (var i = 0; i < 33; i++) 'en-x-${i.toString().padLeft(2, '0')}': 'Label'},
      {'en': 'a' * 4097},
    ]) {
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(
          _rawSchema([
            {..._rawText('f'), 'label': label},
          ]),
        ),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    final accepted = SourceApiV1Codec.decodeSearchSchema(
      _rawSchema([
        {
          ..._rawText('f'),
          'label': {'en': 'a' * 4096},
        },
      ]),
    );
    expect(
      accepted.sections.single.fields.single.label.resolve(LocaleTag.tryParse('en')!),
      'a' * 4096,
    );
    expect(
      () => SourceApiV1Codec.decodeSearchRequest({
        'values': {
          'a' * 129: {'kind': 'boolean', 'value': false},
        },
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });
  test('aggregate field and choice cardinality reject before reading otherwise bounded lists', () {
    for (final materialize in [false, true]) {
      final fields = _UnreadableList(33);
      final schema = {
        'sections': [
          _rawSection('first', [for (var i = 0; i < 32; i++) _rawText('f$i')]),
          _rawSection('second', fields),
        ],
        'sorts': <Object?>[],
      };
      expect(
        () => materialize
            ? SourceApiV1Codec.decodeSearchSchema(schema)
            : SourceApiV1Codec.canonicalizeMethodResult('getSearchSchema', schema),
        throwsA(
          isA<SourceApiV1CodecException>().having((error) => error.code, 'code', 'fields.too_many'),
        ),
      );
      expect(fields.reads, 0);
      final included = _UnreadableList(500);
      final excluded = _UnreadableList(501);
      final request = {
        'values': {
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': included,
            'excluded': excluded,
          },
        },
      };
      expect(
        () => materialize
            ? SourceApiV1Codec.decodeSearchRequest(request)
            : SourceApiV1Codec.canonicalizeMethodParams('search', request),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'choices.too_many',
          ),
        ),
      );
      expect([included.reads, excluded.reads], everyElement(0));
    }
  });
}

final _label = LocalizedText({LocaleTag.tryParse('en')!: 'Label'});
SearchSection _section(String id, List<SearchField> fields) =>
    SearchSection(id: id, label: _label, kind: SearchSectionKind.basic, fields: fields);
SourceSearchSchema _schema() => SourceSearchSchema(
  sections: [
    _section('local', [
      TextField(id: 'text', label: _label, defaultValue: const TextValue('default')),
      NumberField(id: 'number', label: _label, min: 0, defaultValue: NumberValue(4)),
      BooleanField(id: 'boolean', label: _label, defaultValue: const BooleanValue(true)),
      SingleChoiceField(
        id: 'single',
        label: _label,
        options: [
          ChoiceOption.local(id: 'a', label: _label),
          ChoiceOption.local(id: 'b', label: _label),
        ],
        defaultValue: SingleChoiceValue('a'),
      ),
      MultiChoiceField(
        id: 'multi',
        label: _label,
        options: [ChoiceOption.local(id: 'a', label: _label)],
        defaultPositiveMode: PositiveMatchMode.all,
      ),
      RangeField(
        id: 'range',
        label: _label,
        min: 0,
        max: 10,
        defaultValue: RangeValue(min: 2, max: 3),
      ),
    ]),
  ],
  sorts: [
    SortDefinition(id: 'local', label: _label, directions: [SourceSortDirection.ascending]),
  ],
);
Map<String, Object?> _rawText(String id) => {
  'id': id,
  'label': {'en': 'Label'},
  'kind': 'text',
};
Map<String, Object?> _rawSection(String id, List<Object?> fields) => {
  'id': id,
  'label': {'en': 'Label'},
  'kind': 'basic',
  'fields': fields,
};
Map<String, Object?> _rawSchema(List<Object?> fields) => {
  'sections': [_rawSection('local', fields)],
  'sorts': [],
};

final class _ChangingCardinality extends ListBase<Object?> {
  _ChangingCardinality(this.before, this.after);
  final int before;
  final int after;
  int lengthReads = 0;
  int captureReads = 0;
  @override
  int get length => ++lengthReads == 1 ? before : after;
  @override
  set length(int value) => throw UnsupportedError('fixture');

  @override
  Object? operator [](int index) {
    captureReads++;
    throw StateError('Changing cardinality must reject before access.');
  }

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}

final class _UnreadableList extends ListBase<Object?> {
  _UnreadableList(this.count);
  final int count;
  int reads = 0;
  @override
  int get length => count;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  Object? operator [](int index) {
    reads++;
    throw StateError('Must reject before reading.');
  }

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}

final class _UnreadableMap extends MapBase<Object?, Object?> {
  int keyReads = 0;
  @override
  int get length => 65;
  @override
  Iterable<Object?> get keys {
    keyReads++;
    throw StateError('Must reject before reading.');
  }

  @override
  Object? operator [](Object? key) => throw StateError('Must not read.');
  @override
  void operator []=(Object? key, Object? value) => throw UnsupportedError('fixture');
  @override
  void clear() => throw UnsupportedError('fixture');
  @override
  Object? remove(Object? key) => throw UnsupportedError('fixture');
}

final class _UnreadableTypedList<T> extends ListBase<T> {
  _UnreadableTypedList(this.count);
  final int count;
  int reads = 0;
  @override
  int get length => count;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  T operator [](int index) {
    reads++;
    throw StateError('Must reject before reading.');
  }

  @override
  void operator []=(int index, T value) => throw UnsupportedError('fixture');
}

final class _GrowingTypedList<T> extends ListBase<T> {
  _GrowingTypedList(this.value);
  final T value;
  int reads = 0;
  @override
  int get length => reads == 0 ? 1 : 1000000;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  T operator [](int index) {
    reads++;
    return value;
  }

  @override
  void operator []=(int index, T value) => throw UnsupportedError('fixture');
}
