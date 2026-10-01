import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  late Map<String, Object?> fixtures;

  setUpAll(() async {
    fixtures =
        jsonDecode(
              await File('test/fixtures/api_v1_fixtures.json').readAsString(),
            )
            as Map<String, Object?>;
  });

  test('encodes every exact method to the independent frozen fixture', () {
    final values = _fixtureValues();
    for (final method in SourceApiV1Codec.methodNames) {
      final fixture = fixtures[method]! as Map<String, Object?>;
      expect(
        SourceApiV1Codec.encodeMethodParams(method, values[method]!.$1),
        fixture['params'],
        reason: '$method params',
      );
      expect(
        SourceApiV1Codec.encodeMethodResult(method, values[method]!.$2),
        fixture['result'],
        reason: '$method result',
      );
    }
  });

  test('decodes independently frozen method fixtures without losing boundary fields', () {
    final searchFixture = fixtures['search']! as Map<String, Object?>;
    final searchParams =
        SourceApiV1Codec.decodeMethodParams(
              'search',
              searchFixture['params'],
            )!
            as SourceSearchRequest;
    final searchResult =
        SourceApiV1Codec.decodeMethodResult(
              'search',
              searchFixture['result'],
            )!
            as SourceSearchResult;
    final details =
        SourceApiV1Codec.decodeMethodResult(
              'getTitle',
              (fixtures['getTitle']! as Map<String, Object?>)['result'],
            )!
            as SourceTitleDetails;
    final home =
        SourceApiV1Codec.decodeMethodResult(
              'getHome',
              (fixtures['getHome']! as Map<String, Object?>)['result'],
            )!
            as SourceHome;
    final readUri =
        SourceApiV1Codec.decodeMethodResult(
              'getInitialReadUrl',
              (fixtures['getInitialReadUrl']! as Map<String, Object?>)['result'],
            )!
            as Uri;

    expect(searchParams.query, 'minimal');
    expect(searchParams.continuation, {'page': 2});
    expect(searchResult.items.single.id.value, 'minimal-title');
    expect(searchResult.nextContinuation, 'cursor-3');
    expect(details.id.value, 'minimal-title');
    expect(details.status, TitleStatus.finished);
    expect(home.sections.single.id, 'latest');
    expect(readUri, Uri.parse('https://example.com/read/minimal-title'));
  });

  test('duplicate title identities and normalized locale collisions fail closed', () {
    final preview = {
      'id': 'same-title',
      'title': {'en': 'Title'},
      'cover': null,
      'status': 'ongoing',
    };
    expect(
      () => SourceApiV1Codec.decodeSearchResult({
        'items': [preview, preview],
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(
      () => SourceApiV1Codec.decodeMethodResult('getTitle', {
        ..._minimumDetails(),
        'title': {'en-US': 'Title', 'en-us': 'Replacement'},
      }),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'locale.duplicate',
        ),
      ),
    );
  });

  test('home title identity is section-local rather than globally unique', () {
    final preview = {
      'id': 'shared-title',
      'title': {'en': 'Title'},
      'cover': null,
      'status': 'ongoing',
    };
    Map<String, Object?> section(String id, List<Object?> items) => {
      'id': id,
      'title': {'en': id},
      'kind': 'custom',
      'layout': 'carousel',
      'items': items,
    };

    final home = SourceApiV1Codec.decodeHome({
      'sections': [
        section('first', [preview]),
        section('second', [preview]),
      ],
    });

    expect(home.sections, hasLength(2));
    expect(
      () => SourceApiV1Codec.decodeHome({
        'sections': [
          section('duplicates', [preview, preview]),
        ],
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('remote URI validation rejects scheme-only paths without a host', () {
    expect(
      () => SourceCover(originalUrl: Uri.parse('https:/cover')),
      throwsArgumentError,
    );
    expect(
      () => SourceApiV1Codec.decodeMethodResult('getInitialReadUrl', 'https:/cover'),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('rejects the independently authored malformed corpus with stable codes', () async {
    final cases =
        jsonDecode(
              await File('test/fixtures/api_v1_invalid_fixtures.json').readAsString(),
            )
            as List<Object?>;
    for (final value in cases) {
      final fixture = value! as Map<String, Object?>;
      expect(
        () => fixture['direction'] == 'params'
            ? SourceApiV1Codec.decodeMethodParams(
                fixture['method']! as String,
                fixture['value'],
              )
            : SourceApiV1Codec.decodeMethodResult(
                fixture['method']! as String,
                fixture['value'],
              ),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            fixture['code'],
          ),
        ),
        reason: fixture['name']! as String,
      );
    }
  });

  test('enforces ID, integer, and continuation limits at their owning boundaries', () {
    final exactId = 'a' * 128;
    expect(SourceApiV1Codec.decodeTitleId(exactId).value, exactId);
    expect(
      () => SourceApiV1Codec.decodeTitleId('a' * 129),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(
      SourceApiV1Codec.decodeTitleDetails({
        ..._minimumDetails(),
        'chapters': 9007199254740991,
      }).chapters,
      9007199254740991,
    );
    expect(
      () => SourceApiV1Codec.decodeTitleDetails({
        ..._minimumDetails(),
        'chapters': 9007199254740992,
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );

    final exactContinuation = 'a' * 16382;
    expect(
      SourceApiV1Codec.encodeSearchRequest(
        SourceSearchRequest(continuation: exactContinuation),
      )['continuation'],
      exactContinuation,
    );
    expect(
      () => SourceApiV1Codec.encodeSearchRequest(
        SourceSearchRequest(continuation: 'a' * 16383),
      ),
      throwsArgumentError,
    );
  });

  test('request and result continuations isolate external and exposed nested mutation', () {
    final nested = <Object?>['before'];
    final continuation = <String, Object?>{'cursor': nested};
    final request = SourceSearchRequest(continuation: continuation);
    final result = SourceSearchResult(items: [], nextContinuation: continuation);
    nested[0] = 'after';
    continuation['late'] = true;
    expect(SourceApiV1Codec.encodeSearchRequest(request)['continuation'], {
      'cursor': ['before'],
    });
    expect(SourceApiV1Codec.encodeSearchResult(result)['nextContinuation'], {
      'cursor': ['before'],
    });
    expect(() => (request.continuation! as Map<String, Object?>).clear(), throwsUnsupportedError);
    expect(
      () =>
          ((result.nextContinuation! as Map<String, Object?>)['cursor']! as List<Object?>).clear(),
      throwsUnsupportedError,
    );
  });

  test('accepts exact API request budget and rejects one-over before wire encoding', () {
    const expectedApiBudget = 260876;
    const expectedWireCeiling = 262144;
    final values = _valuesForEncodedRequestBytes(expectedApiBudget);
    final exact = SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(values: values));
    final wireRequest = const PluginWireProtocolV1().encodeInvocationRequest(
      _FixtureInvocationRequest(
        invocationId: r'\' * 128,
        pluginId: r'\' * 253,
        pluginVersion: r'\' * 128,
        pluginApiVersion: 9007199254740991,
        method: 'm' * 128,
        params: exact,
      ),
    );
    expect(utf8.encode(jsonEncode(exact)).length, expectedApiBudget);
    expect(utf8.encode(jsonEncode(wireRequest)).length, expectedWireCeiling);
    final tail = values['tail']! as TextValue;
    values['tail'] = TextValue('${tail.value}a');
    expect(
      () => SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(values: values)),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('accepts exact API result budget and reserves the full wire success envelope', () {
    const expectedApiBudget = 262121;
    const expectedWireCeiling = 262144;
    expect(SourceApiV1Codec.maxResultBytes, expectedApiBudget);
    final raw = _titleResultForEncodedBytes(expectedApiBudget);

    final names = (raw['altNames']! as Map<String, Object?>)['en']! as List<Object?>;
    final details = SourceTitleDetails(
      id: SourceTitleId('id'),
      title: _text('Title'),
      cover: null,
      status: TitleStatus.ongoing,
      type: TitleType.manga,
      altNames: {LocaleTag.tryParse('en')!: names.cast<String>()},
    );
    final exact = SourceApiV1Codec.encodeTitleDetails(details);
    final wireResponse = PluginInvocationResponseV1.success(exact);

    expect(utf8.encode(jsonEncode(exact)).length, expectedApiBudget);
    expect(utf8.encode(jsonEncode(wireResponse.toJson())).length, expectedWireCeiling);

    names[names.length - 1] = '${names.last}a';
    expect(
      () => SourceApiV1Codec.encodeTitleDetails(details),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('normalization growth is checked against the final result wire budget', () {
    const budget = 262121; // Wire-v1 success envelope leaves this many result bytes.
    final atLimit = _titleResultForEncodedBytes(budget)..['status'] = 'x';
    expect(utf8.encode(jsonEncode(atLimit)).length, budget - 6);
    final canonical = SourceApiV1Codec.canonicalizeMethodResult('getTitle', atLimit);
    expect((canonical! as Map<String, Object?>)['status'], 'unknown');
    expect(utf8.encode(jsonEncode(canonical)).length, budget);

    final overflow = _titleResultForEncodedBytes(budget + 6)..['status'] = 'x';
    expect(utf8.encode(jsonEncode(overflow)).length, budget);
    expect(
      () => SourceApiV1Codec.canonicalizeMethodResult('getTitle', overflow),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'json.json.serialized_too_large',
        ),
      ),
    );
  });

  test('nested continuation accepts 16 KiB and rejects the next serialized byte', () {
    const limit = 16384;
    final overhead = utf8
        .encode(
          jsonEncode({
            'nested': [''],
          }),
        )
        .length;
    for (final isResult in [false, true]) {
      Map<String, Object?> input(List<Object?> nested) => isResult
          ? {
              'items': <Object?>[],
              'nextContinuation': {'nested': nested},
            }
          : {
              'values': <String, Object?>{},
              'continuation': {'nested': nested},
            };
      Object? canonicalize(Map<String, Object?> value) => isResult
          ? SourceApiV1Codec.canonicalizeMethodResult('search', value)
          : SourceApiV1Codec.canonicalizeMethodParams('search', value);

      final nested = <Object?>['a' * (limit - overhead)];
      final accepted = canonicalize(input(nested))! as Map<String, Object?>;
      final key = isResult ? 'nextContinuation' : 'continuation';
      final captured = accepted[key];
      expect(utf8.encode(jsonEncode(captured)).length, limit);
      nested[0] = 'mutated';
      expect(utf8.encode(jsonEncode(captured)).length, limit);
      expect(() => (captured! as Map<String, Object?>)['late'] = true, throwsUnsupportedError);

      expect(
        () => canonicalize(input(<Object?>['a' * (limit - overhead + 1)])),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.json.serialized_too_large',
          ),
        ),
      );
    }
  });

  test('continuation budget stops first ownership traversal of nested lazy values', () {
    for (final isResult in [false, true]) {
      final continuation = _GrowingNestedContinuation();
      final input = isResult
          ? <String, Object?>{
              'items': <Object?>[],
              'nextContinuation': {'nested': continuation},
            }
          : <String, Object?>{
              'values': <String, Object?>{},
              'continuation': {'nested': continuation},
            };
      expect(
        () => isResult
            ? SourceApiV1Codec.canonicalizeMethodResult('search', input)
            : SourceApiV1Codec.canonicalizeMethodParams('search', input),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.json.serialized_too_large',
          ),
        ),
      );
      expect(continuation.reads, greaterThan(64));
      expect(continuation.reads, lessThan(85));
    }
  });

  test('canonical params retain one immutable snapshot for the worker boundary', () {
    final nested = <String, Object?>{
      'values': <String, Object?>{
        'language': <String, Object?>{'kind': 'text', 'value': 'before'},
      },
    };

    final canonical = SourceApiV1Codec.canonicalizeMethodParams('search', nested)!;
    ((nested['values']! as Map<String, Object?>)['language']! as Map<String, Object?>)['value'] =
        'after';
    expect(
      ((canonical as Map<String, Object?>)['values']! as Map<String, Object?>)['language'],
      {'kind': 'text', 'value': 'before'},
    );
    expect(
      () => (canonical['values']! as Map<String, Object?>)['late'] = true,
      throwsUnsupportedError,
    );
  });

  test('canonical snapshots reapply the captured continuation ceiling', () {
    final continuation = _ChangingContinuation();

    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'values': <String, Object?>{},
        'continuation': continuation,
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('direct DTO encoders validate identities in their emitted traversals', () {
    final locale = LocaleTag.tryParse('en')!;
    final title = LocalizedText({locale: 'Title'});
    final preview = SourceTitlePreview(
      id: SourceTitleId('title'),
      title: title,
      cover: null,
      status: TitleStatus.ongoing,
    );

    SourceHomeSection makeSection(List<SourceTitlePreview> items) => SourceHomeSection(
      id: 'latest',
      title: title,
      kind: SourceHomeSectionKind.latest,
      layout: SourceHomeSectionLayout.carousel,
      items: items,
    );
    final homeSection = makeSection(const []);
    final home = SourceHome(_ChangingIdentityList(homeSection));
    expect(
      () => SourceApiV1Codec.encodeHome(home),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'home.sections.duplicate',
        ),
      ),
    );

    final homeWithChangingItems = SourceHome([
      makeSection(_ChangingIdentityList(preview)),
    ]);
    expect(
      () => SourceApiV1Codec.encodeHome(homeWithChangingItems),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'home.items.duplicate',
        ),
      ),
    );
  });

  test('search pages own their ordered items independently of the caller list', () {
    final preview = SourceTitlePreview(
      id: SourceTitleId('original'),
      title: _text('Original'),
      cover: null,
      status: TitleStatus.ongoing,
    );
    final items = <SourceTitlePreview>[preview];
    final result = SourceSearchResult(items: items);
    items.clear();
    expect((SourceApiV1Codec.encodeSearchResult(result)['items']! as List<Object?>).single, {
      'id': 'original',
      'title': {'en': 'Original'},
      'cover': null,
      'status': 'ongoing',
    });
    expect(result.items.clear, throwsUnsupportedError);
  });

  test('home encoders enforce changed emitted collection ceilings', () {
    final locale = LocaleTag.tryParse('en')!;
    final title = LocalizedText({locale: 'Title'});
    SourceTitlePreview preview(int index) => SourceTitlePreview(
      id: SourceTitleId('title-$index'),
      title: title,
      cover: null,
      status: TitleStatus.ongoing,
    );
    SourceHomeSection section(int index, {List<SourceTitlePreview> items = const []}) =>
        SourceHomeSection(
          id: 'section-$index',
          title: title,
          kind: SourceHomeSectionKind.custom,
          layout: SourceHomeSectionLayout.carousel,
          items: items,
        );

    final sections = <SourceHomeSection>[
      for (var index = 0; index <= 32; index += 1) section(index),
    ];
    expect(
      () => SourceApiV1Codec.encodeHome(
        SourceHome(_ChangingEmissionList(sections.take(32).toList(), sections)),
      ),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'home.sections.too_many',
        ),
      ),
    );

    final items = <SourceTitlePreview>[
      for (var index = 0; index <= 100; index += 1) preview(index),
    ];
    expect(
      () => SourceApiV1Codec.encodeHome(
        SourceHome([
          section(
            0,
            items: _ChangingEmissionList(items.take(100).toList(), items),
          ),
        ]),
      ),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'home.items.too_many',
        ),
      ),
    );
  });

  test('empty completed search collections remain empty after backing lists grow', () {
    final items = <SourceTitlePreview>[];
    final result = SourceSearchResult(items: items);
    items.add(
      SourceTitlePreview(
        id: SourceTitleId('late'),
        title: _text('Late'),
        cover: null,
        status: TitleStatus.ongoing,
      ),
    );
    expect(SourceApiV1Codec.encodeSearchResult(result)['items'], isEmpty);
    final sections = <SearchSection>[];
    final schema = SourceSearchSchema(sections: sections);
    final section = SearchSection(id: 'same', label: _text('Label'), kind: SearchSectionKind.basic);
    sections.addAll([section, section]);
    expect(SourceApiV1Codec.encodeSearchSchema(schema)['sections'], isEmpty);
  });
}

Map<String, (Object?, Object)> _fixtureValues() {
  final english = LocaleTag.tryParse('en')!;
  final title = LocalizedText({english: 'Minimal Title'});
  final preview = SourceTitlePreview(
    id: SourceTitleId('minimal-title'),
    title: title,
    cover: SourceCover(thumbnailUrl: Uri.parse('https://example.com/minimal.jpg')),
    status: TitleStatus.ongoing,
  );
  return {
    'getSearchSchema': (
      null,
      _fixtureSchema(),
    ),
    'search': (
      SourceSearchRequest(
        query: 'minimal',
        values: {
          'author': const TextValue('Shinga'),
          'chapters': NumberValue(0),
          'completed': const BooleanValue(false),
          'edition': SingleChoiceValue('regular'),
          'tags': MultiChoiceValue(
            included: ['action-local', 'staff'],
            excluded: ['finished-local'],
          ),
          'years': RangeValue(min: 2020, max: 2026),
        },
        sort: SourceSortSelection(id: 'updated-local', direction: SourceSortDirection.descending),
        continuation: const {'page': 2},
      ),
      SourceSearchResult(items: [preview], nextContinuation: 'cursor-3'),
    ),
    'getTitle': (
      SourceTitleId('minimal-title'),
      SourceTitleDetails(
        id: SourceTitleId('minimal-title'),
        title: title,
        cover: SourceCover(),
        status: TitleStatus.finished,
        type: TitleType.manga,
        altNames: {
          english: const ['Minimal'],
        },
        chapters: 1,
        rating: 8.5,
        releasedAt: DateTime.parse('2024-01-01T00:00:00.000Z'),
        genres: const [TitleGenre.action],
        categories: const [TitleCategory.fullColor],
        authors: const ['Shinga'],
        description: LocalizedText({english: 'Fixture'}),
      ),
    ),
    'getHome': (
      null,
      SourceHome([
        SourceHomeSection(
          id: 'latest',
          title: LocalizedText({english: 'Latest'}),
          kind: SourceHomeSectionKind.latest,
          layout: SourceHomeSectionLayout.carousel,
          items: const [],
        ),
      ]),
    ),
    'getInitialReadUrl': (
      SourceTitleId('minimal-title'),
      Uri.parse('https://example.com/read/minimal-title'),
    ),
  };
}

LocalizedText _text(String value) => LocalizedText({LocaleTag.tryParse('en')!: value});

SourceSearchSchema _fixtureSchema() => SourceSearchSchema(
  sections: [
    SearchSection(
      id: 'basic',
      label: _text('Basic'),
      kind: SearchSectionKind.basic,
      fields: [
        TextField(id: 'author', label: _text('Author'), defaultValue: const TextValue('Shinga')),
        SingleChoiceField(
          id: 'edition',
          label: _text('Edition'),
          options: [
            ChoiceOption.local(id: 'regular', label: _text('Regular')),
            ChoiceOption.type(id: 'manga-local', value: TitleType.manga),
          ],
          defaultValue: SingleChoiceValue('regular'),
        ),
        MultiChoiceField(
          id: 'tags',
          label: _text('Tags'),
          positiveMode: PositiveMatchMode.all,
          allowExclusion: true,
          options: [
            ChoiceOption.genre(id: 'action-local', value: TitleGenre.action),
            ChoiceOption.category(id: 'color-local', value: TitleCategory.fullColor),
            ChoiceOption.status(id: 'finished-local', value: TitleStatus.finished),
            ChoiceOption.local(id: 'staff', label: _text('Staff')),
          ],
          defaultValue: MultiChoiceValue(included: ['staff'], excluded: ['finished-local']),
        ),
      ],
    ),
    SearchSection(
      id: 'advanced',
      label: _text('Advanced'),
      kind: SearchSectionKind.advanced,
      fields: [
        NumberField(id: 'chapters', label: _text('Chapters'), min: 0, defaultValue: NumberValue(0)),
        BooleanField(
          id: 'completed',
          label: _text('Completed'),
          defaultValue: const BooleanValue(false),
        ),
        RangeField(
          id: 'years',
          label: _text('Years'),
          max: 2100,
          defaultValue: RangeValue(min: 2020, max: 2026),
        ),
      ],
    ),
  ],
  sorts: [
    SortDefinition(
      id: 'updated-local',
      label: _text('Updated'),
      directions: [
        SourceSortDirection.ascending,
        SourceSortDirection.descending,
      ],
    ),
  ],
);

Map<String, Object?> _minimumDetails() => const {
  'id': 'id',
  'title': {'en': 'Title'},
  'cover': null,
  'status': 'ongoing',
  'type': 'manga',
  'altNames': {},
  'genres': [],
  'categories': [],
  'authors': [],
};

Map<String, SearchValue> _valuesForEncodedRequestBytes(int targetBytes) {
  final values = <String, SearchValue>{
    for (var index = 0; index < 63; index += 1) 'f$index': TextValue('a' * 4096),
    'tail': const TextValue(''),
  };
  final document = {
    'values': {
      for (final entry in values.entries)
        entry.key: {'kind': 'text', 'value': (entry.value as TextValue).value},
    },
  };
  final missing = targetBytes - utf8.encode(jsonEncode(document)).length;
  values['tail'] = TextValue('z' * missing);
  return values;
}

Map<String, Object?> _titleResultForEncodedBytes(int targetBytes) {
  final names = <Object?>[
    for (var index = 0; index < 63; index += 1) '$index:${'a' * (4096 - '$index:'.length)}',
    '',
  ];
  final document = <String, Object?>{
    ..._minimumDetails(),
    'altNames': <String, Object?>{'en': names},
  };
  final missing = targetBytes - utf8.encode(jsonEncode(document)).length;
  names[names.length - 1] = 'z' * missing;
  return document;
}

final class _GrowingNestedContinuation extends ListBase<Object?> {
  int reads = 0;

  @override
  int get length => 64;

  @override
  set length(int value) => throw UnsupportedError('fixed fixture');

  @override
  Object? operator [](int index) {
    reads += 1;
    return reads <= 64 ? 'a' : 'a' * 1024;
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed fixture');
  }
}

final class _ChangingContinuation extends ListBase<Object?> {
  var _reads = 0;

  @override
  int get length => 1;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    _reads += 1;
    return _reads == 1 ? 'before' : 'a' * 16383;
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingIdentityList<T> extends ListBase<T> {
  _ChangingIdentityList(this._value);

  final T _value;
  var _iterations = 0;

  @override
  int get length => 1;

  @override
  Iterator<T> get iterator {
    _iterations += 1;
    return (_iterations < 2 ? [_value] : [_value, _value]).iterator;
  }

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  T operator [](int index) => _value;

  @override
  void operator []=(int index, T value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingEmissionList<T> extends ListBase<T> {
  _ChangingEmissionList(this._before, this._after);

  final List<T> _before;
  final List<T> _after;
  var _iterations = 0;

  @override
  int get length => _before.length;

  @override
  Iterator<T> get iterator {
    _iterations += 1;
    return (_iterations < 2 ? _before : _after).iterator;
  }

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  T operator [](int index) => _before[index];

  @override
  void operator []=(int index, T value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _FixtureInvocationRequest implements PluginInvocationRequest {
  const _FixtureInvocationRequest({
    required this.invocationId,
    required this.pluginId,
    required this.pluginVersion,
    required this.pluginApiVersion,
    required this.method,
    required this.params,
  });

  @override
  final String invocationId;

  @override
  final String pluginId;

  @override
  final String pluginVersion;

  @override
  final int pluginApiVersion;

  @override
  final String method;

  @override
  final Object? params;
}
