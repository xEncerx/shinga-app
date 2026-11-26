import 'dart:collection';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('integer domains and unilateral ranges preserve native selection semantics', () {
    final integer = RangeField(id: 'r', label: _label, min: 0, max: 10, integerOnly: true);
    final number = NumberField(id: 'n', label: _label, min: 0, max: 10, integerOnly: true);
    for (final selected in [
      RangeValue(min: 0.0),
      RangeValue(max: 10.0),
      RangeValue(min: 0, max: 10),
    ]) {
      SearchSchemaValidator.validateValue(integer, selected);
      final selectedAgain = SourceSearchRequest(values: {'r': selected}).values['r']! as RangeValue;
      expect([selectedAgain.min, selectedAgain.max], [selected.min, selected.max]);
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
    }
    expect(RangeValue.new, throwsArgumentError);
    final fractional = RangeField(id: 'r', label: _label, min: 0, max: 10);
    SearchSchemaValidator.validateValue(fractional, RangeValue(min: 1.5));
    SearchSchemaValidator.validateValue(NumberField(id: 'n', label: _label), NumberValue(1.5));
    final normalized = RangeValue(max: 0.0);
    expect(normalized.min, isNull);
    expect(normalized.max, 0.0);
    for (final range in <(num?, num?)>[
      (null, null),
      (2, 1),
      (double.nan, null),
      (null, double.infinity),
      (9007199254740992.0, null),
    ]) {
      expect(() => RangeValue(min: range.$1, max: range.$2), throwsArgumentError);
    }
  });

  test('declared matching defaults must agree while supported active modes may differ', () {
    final options = [ChoiceOption(id: 'a', label: _label)];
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
  });
  test('selection owns explicit matching; declarations only initialize and constrain', () {
    final label = _label;
    final modes = [PositiveMatchMode.all, PositiveMatchMode.any];
    final field = MultiChoiceField(
      id: 'tags',
      label: label,
      options: [ChoiceOption(id: 'a', label: label)],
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
    expect((request.values['tags']! as MultiChoiceValue).positiveMode, PositiveMatchMode.any);
    expect((request.values['tags']! as MultiChoiceValue).included, ['a']);
    expect((request.values['tags']! as MultiChoiceValue).excluded, isEmpty);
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
    final capturedField = schema.sections.single.fields.single as MultiChoiceField;
    expect(capturedField.defaultPositiveMode, PositiveMatchMode.all);
    expect(capturedField.positiveModes, field.positiveModes);
    expect(PositiveMatchMode.fromId('future'), isNull);
  });
  test('query-only never inherits valid local defaults or a sort', () {
    final schema = _schema();
    final request = SourceSearchRequest(query: 'title');
    SearchSchemaValidator.validateRequest(schema, request);
    expect(request.query, 'title');
    expect(request.values, isEmpty);
    expect(request.sort, isNull);
    final explicit = SourceSearchRequest(
      values: {
        'number': NumberValue(0),
        'boolean': const BooleanValue(false),
        'text': const TextValue(''),
      },
    );
    SearchSchemaValidator.validateRequest(schema, explicit);
    final decoded = explicit;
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
    final options = [ChoiceOption(id: 'a', label: _label)];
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
    expect(
      () => NumberField(
        id: 'n',
        label: _label,
        min: 0,
        defaultValue: NumberValue(-1),
      ),
      throwsArgumentError,
    );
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

  test('options require only local identity and a valid source-owned label', () {
    expect(
      () => ChoiceOption(id: '', label: _label),
      throwsArgumentError,
    );
    final russian = LocalizedText({LocaleTag.tryParse('ru')!: 'Термин источника'});
    final mixed = SourceSearchSchema(
      sections: [
        _section('section', [
          SingleChoiceField(
            id: 's',
            label: _label,
            options: [
              ChoiceOption(id: 'local-action', label: russian),
              ChoiceOption(id: 'staff', label: russian),
            ],
          ),
        ]),
      ],
    );
    final options = (mixed.sections.single.fields.single as SingleChoiceField).options;
    expect(options.map((option) => option.label.resolve(LocaleTag.tryParse('en')!)), [
      'Термин источника',
      'Термин источника',
    ]);
    expect(
      () => SearchSchemaValidator.validateRequest(
        mixed,
        SourceSearchRequest(values: {'s': SingleChoiceValue('Термин источника')}),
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
          ChoiceOption(id: 'a', label: _label),
          ChoiceOption(id: 'a', label: _label),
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
            options: [ChoiceOption(id: 'a', label: _label)],
          ),
          SingleChoiceField(
            id: 'two',
            label: _label,
            options: [ChoiceOption(id: 'a', label: _label)],
          ),
        ]),
      ],
    );
    expect(valid.sections.map((section) => section.id), ['empty', 'fields']);
    final choiceFields = valid.sections.last.fields.cast<SingleChoiceField>();
    expect(choiceFields.map((field) => field.options.single.id), ['a', 'a']);
  });

  test('exact semantic ceilings are accepted and one-over rejected', () {
    final fields = [for (var i = 0; i < 64; i++) TextField(id: 'f$i', label: _label)];
    final sections = [
      for (var i = 0; i < 64; i++) _section('s$i', [fields[i]]),
    ];
    final schema = SourceSearchSchema(sections: sections);
    expect(schema.sections.last.id, 's63');
    expect(schema.sections.last.fields.single.id, 'f63');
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
    final options = [for (var i = 0; i < 1000; i++) ChoiceOption(id: 'o$i', label: _label)];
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
    final request = SourceSearchRequest(values: {'m': value});
    final selected = request.values['m']! as MultiChoiceValue;
    expect(selected.included, value.included);
    expect(selected.excluded, value.excluded);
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
          ChoiceOption(id: 'extra', label: _label),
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
    expect(sorted.sorts.last.id, 'sort999');
    expect(sorted.sorts.last.directions, [SourceSortDirection.ascending]);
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

  test('completed declarations and selections own immutable ordered snapshots', () {
    final options = [
      ChoiceOption(id: 'a', label: _label),
      ChoiceOption(id: 'b', label: _label),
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
      options: [ChoiceOption(id: 'a', label: _label)],
    );
    final multi = MultiChoiceField(
      id: 'm',
      label: _label,
      options: [ChoiceOption(id: 'a', label: _label)],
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
    final request = SourceSearchRequest(continuation: continuation);
    expect(request.continuation, continuation);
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
          ChoiceOption(id: 'a', label: _label),
          ChoiceOption(id: 'b', label: _label),
        ],
        defaultValue: SingleChoiceValue('a'),
      ),
      MultiChoiceField(
        id: 'multi',
        label: _label,
        options: [ChoiceOption(id: 'a', label: _label)],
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
