import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  late Map<String, Object?> fixtures;
  final label = _text('Title');
  test(
    'title identities own a 1024 UTF8 ceiling across standalone preview detail and home codecs',
    () {
      for (final value in ['a' * 1024, 'é' * 512]) {
        final id = SourceTitleId(value);
        expect(SourceApiV1Codec.encodeTitleId(id), value);
        expect(SourceApiV1Codec.decodeTitleId(value).value, value);
        expect(SourceApiV1Codec.canonicalizeMethodParams('getTitle', value), value);
        expect(SourceApiV1Codec.canonicalizeMethodParams('getInitialReadUrl', value), value);
        final preview = SourceTitlePreview(
          id: id,
          title: label,
          cover: null,
        );
        final page = SourceSearchResult(items: [preview]);
        expect(
          SourceApiV1Codec.decodeSearchResult(
            SourceApiV1Codec.encodeSearchResult(page),
          ).items.single.id.value,
          value,
        );
        final details = SourceTitleDetails(
          id: id,
          title: label,
          cover: null,
        );
        expect(
          SourceApiV1Codec.decodeTitleDetails(
            SourceApiV1Codec.encodeTitleDetails(details),
          ).id.value,
          value,
        );
        final home = SourceHome([
          SourceHomeSection(
            id: 'section',
            title: label,
            kind: SourceHomeSectionKind.latest,
            layout: SourceHomeSectionLayout.carousel,
            items: [preview],
          ),
        ]);
        expect(
          SourceApiV1Codec.decodeHome(
            SourceApiV1Codec.encodeHome(home),
          ).sections.single.items.single.id.value,
          value,
        );
      }
      for (final value in ['a' * 1025, '${'é' * 512}a', ' ']) {
        expect(() => SourceTitleId(value), throwsArgumentError);
        expect(
          () => SourceApiV1Codec.decodeTitleId(value),
          throwsA(
            isA<SourceApiV1CodecException>().having(
              (error) => error.code,
              'ID',
              'title.id.invalid',
            ),
          ),
        );
        expect(
          () => SourceApiV1Codec.decodeSearchResult({
            'items': [
              {
                'id': value,
                'title': {'ru': 'Название'},
                'cover': null,
              },
            ],
          }),
          throwsA(isA<SourceApiV1CodecException>()),
        );
        expect(
          () => SourceApiV1Codec.decodeTitleDetails({
            'id': value,
            'title': {'ru': 'Название'},
            'cover': null,
            'altNames': <Object?>[],
            'genres': <Object>[],
            'categories': <Object>[],
            'authors': <Object>[],
          }),
          throwsA(isA<SourceApiV1CodecException>()),
        );
      }
    },
  );
  test('search option and home-section identifiers retain their original 128 UTF8 ceiling', () {
    final exact = 'é' * 64;
    final over = '${exact}a';
    expect(TextField(id: exact, label: label).id, exact);
    expect(() => TextField(id: over, label: label), throwsArgumentError);
    expect(() => ChoiceOption(id: over, label: label), throwsArgumentError);
    SourceHome home(String id) => SourceHome([
      SourceHomeSection(
        id: id,
        title: label,
        kind: SourceHomeSectionKind.latest,
        layout: SourceHomeSectionLayout.carousel,
        items: <SourceTitlePreview>[],
      ),
    ]);
    expect(SourceApiV1Codec.encodeHome(home(exact)), isNotNull);
    expect(() => home(over), throwsArgumentError);
  });

  setUpAll(() async {
    fixtures =
        jsonDecode(
              await File('test/fixtures/api_v1_fixtures.json').readAsString(),
            )
            as Map<String, Object?>;
  });

  test('encodes every exact method to the independent frozen fixture', () {
    final values = _fixtureValues();
    expect(SourceApiV1Codec.methodNames, [
      'getSearchSchema',
      'search',
      'getTitle',
      'getHome',
      'getInitialReadUrl',
    ]);
    for (final entry in fixtures.entries) {
      final method = entry.key;
      final fixture = entry.value! as Map<String, Object?>;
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
    final schema =
        SourceApiV1Codec.decodeMethodResult(
              'getSearchSchema',
              (fixtures['getSearchSchema']! as Map<String, Object?>)['result'],
            )!
            as SourceSearchSchema;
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
    expect(schema.sections.map((section) => section.kind), [
      SearchSectionKind.basic,
      SearchSectionKind.advanced,
    ]);
    expect(
      (schema.sections.first.fields[2] as MultiChoiceField).defaultPositiveMode,
      PositiveMatchMode.all,
    );
    expect(schema.sorts.single.directions, [
      SourceSortDirection.ascending,
      SourceSortDirection.descending,
    ]);
    expect(searchParams.sort!.direction, SourceSortDirection.descending);
    expect(searchParams.continuation, {'page': 2});
    expect(searchResult.items.single.id.value, 'minimal-title');
    expect(searchResult.nextContinuation, 'cursor-3');
    expect(details.id.value, 'minimal-title');
    expect(details.status!.resolve(LocaleTag.tryParse('en')!), 'Finished');
    expect(home.sections.single.id, 'latest');
    expect(home.sections.single.kind, SourceHomeSectionKind.latest);
    expect(home.sections.single.layout, SourceHomeSectionLayout.carousel);
    expect(readUri, Uri.parse('https://example.com/read/minimal-title'));
  });

  test('home enum spellings match the independently specified complete wire corpus', () {
    const cases = [
      (
        'recommended',
        SourceHomeSectionKind.recommended,
        'carousel',
        SourceHomeSectionLayout.carousel,
      ),
      ('latest', SourceHomeSectionKind.latest, 'grid', SourceHomeSectionLayout.grid),
      ('popular', SourceHomeSectionKind.popular, 'carousel', SourceHomeSectionLayout.carousel),
      ('trending', SourceHomeSectionKind.trending, 'grid', SourceHomeSectionLayout.grid),
      ('custom', SourceHomeSectionKind.custom, 'carousel', SourceHomeSectionLayout.carousel),
    ];
    final wire = {
      'sections': [
        for (final entry in cases)
          {
            'id': entry.$1,
            'title': {'en': 'Section'},
            'kind': entry.$1,
            'layout': entry.$3,
            'items': <Object?>[],
          },
      ],
    };
    final home = SourceApiV1Codec.decodeMethodResult('getHome', wire)! as SourceHome;
    for (var index = 0; index < cases.length; index++) {
      expect(home.sections[index].kind, cases[index].$2);
      expect(home.sections[index].layout, cases[index].$4);
    }
    final typed = SourceHome([
      for (final entry in cases)
        SourceHomeSection(
          id: entry.$1,
          title: _text('Section'),
          kind: entry.$2,
          layout: entry.$4,
          items: const [],
        ),
    ]);
    expect(SourceApiV1Codec.encodeMethodResult('getHome', typed), wire);
    expect(SourceApiV1Codec.canonicalizeMethodResult('getHome', wire), wire);
  });

  test('any positive mode and ascending selection survive independent reception and emission', () {
    final wire = {
      'sections': [
        {
          'id': 's',
          'label': {'en': 'Section'},
          'kind': 'advanced',
          'fields': [
            {
              'id': 'tags',
              'label': {'en': 'Tags'},
              'kind': 'multiChoice',
              'defaultPositiveMode': 'any',
              'positiveModes': ['any'],
              'allowExclusion': false,
              'options': [
                {
                  'id': 'local',
                  'label': {'en': 'Local'},
                },
              ],
            },
          ],
        },
      ],
      'sorts': <Object?>[],
    };
    final schema =
        SourceApiV1Codec.decodeMethodResult('getSearchSchema', wire)! as SourceSearchSchema;
    expect(schema.sections.single.kind, SearchSectionKind.advanced);
    expect(
      (schema.sections.single.fields.single as MultiChoiceField).defaultPositiveMode,
      PositiveMatchMode.any,
    );
    final typed = SourceSearchSchema(
      sections: [
        SearchSection(
          id: 's',
          label: _text('Section'),
          kind: SearchSectionKind.advanced,
          fields: [
            MultiChoiceField(
              id: 'tags',
              label: _text('Tags'),
              defaultPositiveMode: PositiveMatchMode.any,
              options: [ChoiceOption(id: 'local', label: _text('Local'))],
            ),
          ],
        ),
      ],
    );
    expect(SourceApiV1Codec.encodeMethodResult('getSearchSchema', typed), wire);
    const request = {
      'values': <String, Object?>{},
      'sort': {'id': 'order', 'direction': 'ascending'},
    };
    expect(
      SourceApiV1Codec.decodeSearchRequest(request).sort!.direction,
      SourceSortDirection.ascending,
    );
    expect(
      SourceApiV1Codec.encodeSearchRequest(
        SourceSearchRequest(
          sort: SourceSortSelection(id: 'order', direction: SourceSortDirection.ascending),
        ),
      ),
      request,
    );
  });

  test('unknown method spellings cannot select any codec or canonical route', () {
    for (final method in ['getTitle ', 'GetHome', 'getSearchSchemaV2', '']) {
      for (final operation in <Object? Function()>[
        () => SourceApiV1Codec.canonicalizeMethodParams(method, null),
        () => SourceApiV1Codec.canonicalizeMethodResult(method, null),
        () => SourceApiV1Codec.decodeMethodParams(method, null),
        () => SourceApiV1Codec.decodeMethodResult(method, null),
        () => SourceApiV1Codec.encodeMethodParams(method, null),
        () => SourceApiV1Codec.encodeMethodResult(method, null),
      ]) {
        expect(
          operation,
          throwsA(
            isA<SourceApiV1CodecException>().having(
              (error) => error.code,
              'code',
              'method.unknown',
            ),
          ),
        );
      }
    }
  });

  test('duplicate title identities and normalized locale collisions fail closed', () {
    final preview = {
      'id': 'same-title',
      'title': {'en': 'Title'},
      'cover': null,
      'status': {'en': 'Ongoing'},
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
      'status': {'en': 'Ongoing'},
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
      expect(
        () => fixture['direction'] == 'params'
            ? SourceApiV1Codec.canonicalizeMethodParams(
                fixture['method']! as String,
                fixture['value'],
              )
            : SourceApiV1Codec.canonicalizeMethodResult(
                fixture['method']! as String,
                fixture['value'],
              ),
        _codecCode(fixture['code']! as String),
        reason: '${fixture['name']} canonical admission',
      );
    }
  });

  test('enforces ID, integer, and continuation limits at their owning boundaries', () {
    final exactId = 'a' * 1024;
    expect(SourceApiV1Codec.decodeTitleId(exactId).value, exactId);
    expect(
      () => SourceApiV1Codec.decodeTitleId('a' * 1025),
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

  test('accepts the exact retained API request ceiling and rejects its next byte', () {
    const expectedApiBudget = 260876;
    final values = _valuesForEncodedRequestBytes(expectedApiBudget);
    final exact = SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(values: values));
    expect(utf8.encode(jsonEncode(exact)).length, expectedApiBudget);
    expect(
      CapturedPluginInvocationRequest(
        invocationId: r'\' * 128,
        pluginId: r'\' * 253,
        pluginVersion: r'\' * 128,
        pluginApiVersion: 9007199254740991,
        method: 'm' * 128,
        params: exact,
      ).params,
      exact,
    );
    final tail = values['tail']! as TextValue;
    values['tail'] = TextValue('${tail.value}a');
    expect(
      () => SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(values: values)),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test(
    'accepts the exact retained API result ceiling and rejects an independent one-over value',
    () {
      const expectedApiBudget = 262121;
      expect(SourceApiV1Codec.maxResultBytes, expectedApiBudget);
      final raw = _titleResultForEncodedBytes(expectedApiBudget);

      final names = raw['altNames']! as List<Object?>;
      final details = SourceTitleDetails(
        id: SourceTitleId('id'),
        title: _text('Title'),
        cover: null,
        status: _text('Ongoing'),
        type: _text('Manga'),
        altNames: names.cast<String>(),
      );
      final exact = SourceApiV1Codec.encodeTitleDetails(details);
      final response = PluginInvocationResponse.success(exact);

      expect(utf8.encode(jsonEncode(exact)).length, expectedApiBudget);
      expect(response.result, exact);

      final over = _titleResultForEncodedBytes(expectedApiBudget + 1);
      final independent = SourceTitleDetails(
        id: SourceTitleId('id'),
        title: _text('Title'),
        cover: null,
        status: _text('Ongoing'),
        type: _text('Manga'),
        altNames: (over['altNames']! as List<Object?>).cast<String>(),
      );
      expect(
        () => SourceApiV1Codec.encodeTitleDetails(independent),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    },
  );

  test(
    'search request admits payload node10000 and rejects10001 through every public codec path',
    () {
      // Root + values =2. Each multiChoice adds5 nodes plus choices:
      // 38*(5+256) + (5+75) +2 =10000.
      final exact = _nodeBoundaryRequest(75);
      for (final read in <Object? Function(Object?)>[
        (value) => SourceApiV1Codec.canonicalizeMethodParams('search', value),
        SourceApiV1Codec.decodeSearchRequest,
      ]) {
        final admitted = read(exact);
        if (admitted is SourceSearchRequest) {
          expect((admitted.values['f38']! as MultiChoiceValue).included, hasLength(75));
        } else {
          expect(admitted, exact);
          expect(
            CapturedPluginInvocationRequest(
              invocationId: 'nodes',
              pluginId: 'fixture',
              pluginVersion: '1',
              pluginApiVersion: 1,
              method: 'search',
              params: admitted,
            ).params,
            exact,
          );
        }
        expect(
          () => read(_nodeBoundaryRequest(76)),
          throwsA(
            isA<SourceApiV1CodecException>().having(
              (error) => error.code,
              'code',
              'json.json.too_many_nodes',
            ),
          ),
        );
      }
      expect(SourceApiV1Codec.encodeSearchRequest(_typedNodeBoundaryRequest(75)), exact);
      expect(
        () => SourceApiV1Codec.encodeSearchRequest(_typedNodeBoundaryRequest(76)),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.too_many_nodes',
          ),
        ),
      );
    },
  );

  test('search result admits exactly10000 aggregate nodes without a terminal reserve', () {
    // Root/items=2, 100 previews*(map/id/title-map/32 texts/cover/status-map/text)=3800.
    // Continuation=1 root+7 arrays+6000+190 zeros=6198. Total=10000.
    final exact = _nodeBoundaryResult(190);
    expect(SourceApiV1Codec.canonicalizeMethodResult('search', exact), exact);
    final decoded = SourceApiV1Codec.decodeSearchResult(exact);
    expect(decoded.items, hasLength(100));
    expect((decoded.nextContinuation! as List<Object?>).last, hasLength(190));
    expect(PluginInvocationResponse.success(exact).result, exact);
    expect(SourceApiV1Codec.encodeSearchResult(_typedNodeBoundaryResult(190)), exact);
    final over = _nodeBoundaryResult(191);
    for (final read in <Object? Function(Object?)>[
      (value) => SourceApiV1Codec.canonicalizeMethodResult('search', value),
      SourceApiV1Codec.decodeSearchResult,
    ]) {
      expect(
        () => read(over),
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.json.too_many_nodes',
          ),
        ),
      );
    }
    expect(
      () => SourceApiV1Codec.encodeSearchResult(_typedNodeBoundaryResult(191)),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'json.json.too_many_nodes',
        ),
      ),
    );
  });

  test(
    'full API payload container31 with scalar32 survives admission and container32 fails locally',
    () {
      final exact = jsonDecode('${'[' * 31}true${']' * 31}');
      final over = jsonDecode('${'[' * 32}true${']' * 32}');
      final request = <String, Object?>{'values': <String, Object?>{}, 'continuation': exact};
      final result = <String, Object?>{'items': <Object?>[], 'nextContinuation': exact};
      expect(SourceApiV1Codec.canonicalizeMethodParams('search', request), request);
      expect(SourceApiV1Codec.decodeSearchRequest(request).continuation, exact);
      expect(
        SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(continuation: exact)),
        request,
      );
      expect(
        CapturedPluginInvocationRequest(
          invocationId: 'depth',
          pluginId: 'fixture',
          pluginVersion: '1',
          pluginApiVersion: 1,
          method: 'search',
          params: request,
        ).params,
        request,
      );
      expect(SourceApiV1Codec.canonicalizeMethodResult('search', result), result);
      expect(SourceApiV1Codec.decodeSearchResult(result).nextContinuation, exact);
      expect(
        SourceApiV1Codec.encodeSearchResult(SourceSearchResult(items: [], nextContinuation: exact)),
        result,
      );
      expect(PluginInvocationResponse.success(result).result, result);
      for (final reject in <Object? Function()>[
        () => SourceApiV1Codec.canonicalizeMethodParams('search', {
          'values': <String, Object?>{},
          'continuation': over,
        }),
        () => SourceApiV1Codec.decodeSearchRequest({
          'values': <String, Object?>{},
          'continuation': over,
        }),
        () => SourceApiV1Codec.canonicalizeMethodResult('search', {
          'items': <Object?>[],
          'nextContinuation': over,
        }),
        () => SourceApiV1Codec.decodeSearchResult({
          'items': <Object?>[],
          'nextContinuation': over,
        }),
      ]) {
        expect(
          reject,
          throwsA(
            isA<SourceApiV1CodecException>().having(
              (error) => error.code,
              'code',
              'json.json.too_deep',
            ),
          ),
        );
      }
      for (final encode in <Object? Function()>[
        () => SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(continuation: over)),
        () => SourceApiV1Codec.encodeSearchResult(
          SourceSearchResult(items: [], nextContinuation: over),
        ),
      ]) {
        expect(
          encode,
          throwsA(
            isA<SourceApiV1CodecException>().having((error) => error.code, 'code', 'json.too_deep'),
          ),
        );
      }
    },
  );

  test('omitted null metadata does not bypass the received result byte ceiling', () {
    const budget = 262121;
    final raw = _titleResultForEncodedBytes(budget)
      ..['status'] = null
      ..['type'] = null;
    final names = raw['altNames']! as List<Object?>;
    names[names.length - 1] =
        '${names.last}${'z' * (budget - utf8.encode(jsonEncode(raw)).length)}';
    expect(utf8.encode(jsonEncode(raw)).length, budget);
    final canonical = SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw)! as Map;
    expect(canonical.containsKey('status'), isFalse);
    expect(canonical.containsKey('type'), isFalse);
    final decoded = SourceApiV1Codec.decodeTitleDetails(raw);
    expect(decoded.status, isNull);
    expect(decoded.type, isNull);
    names[names.length - 1] = '${names.last}z';
    expect(utf8.encode(jsonEncode(raw)).length, budget + 1);
    for (final read in <Object? Function(Object?)>[
      (value) => SourceApiV1Codec.canonicalizeMethodResult('getTitle', value),
      SourceApiV1Codec.decodeTitleDetails,
    ]) {
      expect(() => read(raw), _codecCode('json.json.serialized_too_large'));
    }
  });

  test(
    'complete title metadata survives emission and consumer reception without unknown fields',
    () {
      final exact = <String, Object?>{
        ..._minimumDetails(),
        'chapters': 1,
        'views': 2,
        'volumes': 3,
        'favorites': 4,
        'rating': 5.0,
        'scoredBy': 6,
        'releasedAt': '2020-01-01T00:00:00.000Z',
        'endedAt': '2021-01-01T00:00:00.000Z',
      };
      expect(exact, hasLength(17));
      expect(SourceApiV1Codec.canonicalizeMethodResult('getTitle', exact), exact);
      expect(SourceApiV1Codec.decodeTitleDetails(exact).chapters, 1);
      final oneOver = {
        ...exact,
        'description': {'en': 'Description'},
      };
      expect(oneOver, hasLength(18));
      final typed = SourceTitleDetails(
        id: SourceTitleId('id'),
        title: _text('Title'),
        cover: null,
        status: _text('Ongoing'),
        type: _text('Manga'),
        chapters: 1,
        views: 2,
        volumes: 3,
        favorites: 4,
        rating: 5,
        scoredBy: 6,
        releasedAt: DateTime.utc(2020),
        endedAt: DateTime.utc(2021),
        description: _text('Description'),
      );
      final emitted = SourceApiV1Codec.encodeTitleDetails(typed);
      expect(emitted, oneOver);
      expect(emitted, hasLength(18));
      expect(SourceApiV1Codec.canonicalizeMethodResult('getTitle', emitted), emitted);
      final decoded = SourceApiV1Codec.decodeTitleDetails(emitted);
      expect(SourceApiV1Codec.encodeTitleDetails(decoded), emitted);
      for (final read in <Object? Function(Object?)>[
        (value) => SourceApiV1Codec.canonicalizeMethodResult('getTitle', value),
        SourceApiV1Codec.decodeTitleDetails,
      ]) {
        expect(
          () => read({...emitted, 'unsupported': null}),
          _codecCode('title_details.fields.invalid'),
        );
      }
    },
  );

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
      final continuation = _OversizedLazyContinuation();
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
      expect(continuation.reads, greaterThan(0));
      expect(continuation.reads, lessThan(continuation.length));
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

  test('canonical continuation retains its first captured value after caller values change', () {
    final continuation = _ChangingContinuation();
    final captured = SourceApiV1Codec.canonicalizeMethodParams('search', {
      'values': <String, Object?>{},
      'continuation': continuation,
    });
    expect(continuation[0], 'a' * 16383);
    expect(captured, {
      'values': <String, Object?>{},
      'continuation': ['before'],
    });
  });

  test('search pages own their ordered items independently of the caller list', () {
    final preview = SourceTitlePreview(
      id: SourceTitleId('original'),
      title: _text('Original'),
      cover: null,
      status: _text('Ongoing'),
    );
    final items = <SourceTitlePreview>[preview];
    final result = SourceSearchResult(items: items);
    items.clear();
    expect((SourceApiV1Codec.encodeSearchResult(result)['items']! as List<Object?>).single, {
      'id': 'original',
      'title': {'en': 'Original'},
      'cover': null,
      'status': {'en': 'Ongoing'},
    });
    expect(result.items.clear, throwsUnsupportedError);
  });

  test('empty completed search collections remain empty after backing lists grow', () {
    final items = <SourceTitlePreview>[];
    final result = SourceSearchResult(items: items);
    items.add(
      SourceTitlePreview(
        id: SourceTitleId('late'),
        title: _text('Late'),
        cover: null,
        status: _text('Ongoing'),
      ),
    );
    expect(SourceApiV1Codec.encodeSearchResult(result)['items'], isEmpty);
    final sections = <SearchSection>[];
    final schema = SourceSearchSchema(sections: sections);
    final section = SearchSection(id: 'same', label: _text('Label'), kind: SearchSectionKind.basic);
    sections.addAll([section, section]);
    expect(SourceApiV1Codec.encodeSearchSchema(schema)['sections'], isEmpty);
  });
  test('raw title reception and typed ownership preserve arbitrary source metadata', () {
    final names = <Object?>['First', '星の別名', 'Другое имя'];
    final raw = <String, Object?>{
      ..._minimumDetails(),
      'status': {'en': 'Provider status'},
      'type': {'en': 'Provider type'},
      'altNames': names,
      'genres': [
        {'en': 'A novel genre'},
        {'en': 'Action'},
        {'en': 'A novel genre'},
      ],
      'categories': [
        {'en': 'A novel category'},
        {'en': 'Full color'},
      ],
      'authors': ['Author'],
    };
    final canonical =
        SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw)! as Map<String, Object?>;
    final decoded = SourceApiV1Codec.decodeTitleDetails(raw);
    final direct = SourceTitleDetails(
      id: SourceTitleId('id'),
      title: _text('Title'),
      cover: null,
      status: _text('Provider status'),
      type: _text('Provider type'),
      altNames: ['First', '星の別名', 'Другое имя'],
      genres: [_text('A novel genre'), _text('Action'), _text('A novel genre')],
      categories: [_text('A novel category'), _text('Full color')],
      authors: ['Author'],
    );
    final expected = <String, Object?>{
      ..._minimumDetails(),
      'status': {'en': 'Provider status'},
      'type': {'en': 'Provider type'},
      'altNames': ['First', '星の別名', 'Другое имя'],
      'genres': [
        {'en': 'A novel genre'},
        {'en': 'Action'},
        {'en': 'A novel genre'},
      ],
      'categories': [
        {'en': 'A novel category'},
        {'en': 'Full color'},
      ],
      'authors': ['Author'],
    };
    names.clear();
    raw.clear();
    expect(canonical, expected);
    expect(decoded.status!.values.values, ['Provider status']);
    expect(decoded.type!.values.values, ['Provider type']);
    expect(decoded.genres.map((label) => label.values.values.single), [
      'A novel genre',
      'Action',
      'A novel genre',
    ]);
    expect(decoded.categories.map((label) => label.values.values.single), [
      'A novel category',
      'Full color',
    ]);
    expect(decoded.altNames, ['First', '星の別名', 'Другое имя']);
    expect(SourceApiV1Codec.encodeTitleDetails(direct), expected);
    expect(() => (canonical['altNames']! as List<Object?>).clear(), throwsUnsupportedError);
    expect(decoded.altNames.clear, throwsUnsupportedError);
  });

  test('title aliases require one bounded unique string list on every wire path', () {
    final readers = <Object? Function(Object?)>[
      SourceApiV1Codec.decodeTitleDetails,
      (raw) => SourceApiV1Codec.decodeMethodResult('getTitle', raw),
      (raw) => SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw),
    ];
    for (final read in readers) {
      final absent = {..._minimumDetails()}..remove('altNames');
      expect(() => read(absent), throwsA(isA<SourceApiV1CodecException>()));
      for (final invalid in <Object?>[
        null,
        {},
        {
          'en': ['Alias'],
        },
        'Alias',
        1,
        [null],
        [1],
        [<Object?>[]],
        [<String, Object?>{}],
        ['same', 'same'],
        [' '],
        ['é' * 2048 + 'a'],
      ]) {
        expect(
          () => read({..._minimumDetails(), 'altNames': invalid}),
          throwsA(isA<SourceApiV1CodecException>()),
        );
      }
      for (final count in [-1, 65]) {
        final names = _ChangingNameLength(initial: count, next: count);
        expect(
          () => read({..._minimumDetails(), 'altNames': names}),
          throwsA(isA<SourceApiV1CodecException>()),
        );
        expect(names.reads, 0);
      }
      for (final names in <List<String>>[
        [],
        List.generate(64, (index) => 'Alias $index'),
        ['é' * 2048],
      ]) {
        final raw = {..._minimumDetails(), 'altNames': names};
        expect(read(raw), isNotNull);
        final decoded = SourceApiV1Codec.decodeTitleDetails(raw);
        expect(decoded.altNames, names);
        expect(SourceApiV1Codec.encodeTitleDetails(decoded)['altNames'], names);
        expect(decoded.altNames.clear, throwsUnsupportedError);
      }
      final growing = _SingleReadNames(grows: true);
      expect(
        () => read({..._minimumDetails(), 'altNames': growing}),
        _codecCode('json.json.collection_mutated'),
      );
      expect(growing.reads, 1);
    }
    for (final name in [' ', '${'é' * 2048}a']) {
      final details = SourceTitleDetails(
        id: SourceTitleId('id'),
        title: _text('Title'),
        cover: null,
        altNames: [name],
      );
      expect(
        () => SourceApiV1Codec.encodeTitleDetails(details),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
    final backing = <Object?>[];
    final canonical =
        SourceApiV1Codec.canonicalizeMethodResult(
              'getTitle',
              {..._minimumDetails(), 'altNames': backing},
            )!
            as Map<String, Object?>;
    backing.add('late');
    expect(canonical['altNames'], isEmpty);
    expect(() => (canonical['altNames']! as List).add('late'), throwsUnsupportedError);
  });

  test('dynamic semantic keys and unknown fields win before JSON key accounting', () {
    final longKey = 'x' * 100000;
    final cases = <(String, bool, Object?, String)>[
      (
        'search',
        false,
        {
          'values': {
            longKey: {'kind': 'boolean', 'value': false},
          },
        },
        'field.id.invalid',
      ),
      (
        'getTitle',
        true,
        {
          ..._minimumDetails(),
          'title': {longKey: 'Title'},
        },
        'locale.invalid',
      ),
      ('getTitle', true, {..._minimumDetails(), longKey: true}, 'title_details.fields.invalid'),
      (
        'search',
        false,
        {
          'values': {
            'f': {'kind': 'text', 'value': '', longKey: true},
          },
        },
        'value.fields.invalid',
      ),
      (
        'getSearchSchema',
        true,
        {
          'sections': [
            {
              'id': 'section',
              'label': {'en': 'Section'},
              'kind': 'basic',
              'fields': [
                {
                  'id': 'f',
                  'label': {'en': 'Field'},
                  'kind': 'text',
                  longKey: true,
                },
              ],
            },
          ],
          'sorts': <Object?>[],
        },
        'field.fields.invalid',
      ),
    ];
    for (final (method, result, raw, code) in cases) {
      expect(
        () => result
            ? SourceApiV1Codec.canonicalizeMethodResult(method, raw)
            : SourceApiV1Codec.canonicalizeMethodParams(method, raw),
        _codecCode(code),
      );
      expect(
        () => result
            ? SourceApiV1Codec.decodeMethodResult(method, raw)
            : SourceApiV1Codec.decodeMethodParams(method, raw),
        _codecCode(code),
      );
    }
  });

  test('alternative-name cardinality is pinned before a hostile second length read', () {
    for (final read in <Object? Function(Object?)>[
      (raw) => SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw),
      SourceApiV1Codec.decodeTitleDetails,
    ]) {
      final names = _ChangingNameLength();
      expect(
        () => read({
          ..._minimumDetails(),
          'altNames': names,
        }),
        _codecCode('json.json.collection_mutated'),
      );
      expect(names.reads, 0);
    }
  });

  test('raw name accessors are consumed once and absent home items stay readonly', () {
    for (final canonical in [true, false]) {
      final names = _SingleReadNames();
      final raw = {
        ..._minimumDetails(),
        'altNames': names,
      };
      if (canonical) {
        final captured =
            SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw)! as Map<String, Object?>;
        expect(captured['altNames'], ['First']);
      } else {
        final decoded = SourceApiV1Codec.decodeTitleDetails(raw);
        expect(decoded.altNames, ['First']);
        expect(SourceApiV1Codec.encodeTitleDetails(decoded)['altNames'], ['First']);
      }
      expect(names.reads, 1);
    }
    final rawItems = <Object?>[];
    final home = SourceApiV1Codec.decodeHome({
      'sections': [
        {
          'id': 'latest',
          'title': {'en': 'Latest'},
          'kind': 'latest',
          'layout': 'carousel',
          'items': rawItems,
        },
      ],
    });
    rawItems.add({'id': 'late'});
    expect(home.sections.single.items, isEmpty);
    expect(SourceApiV1Codec.encodeHome(home), {
      'sections': [
        {
          'id': 'latest',
          'title': {'en': 'Latest'},
          'kind': 'latest',
          'layout': 'carousel',
          'items': <Object?>[],
        },
      ],
    });
    expect(
      () => home.sections.single.items.add(
        SourceTitlePreview(
          id: SourceTitleId('late'),
          title: _text('Late'),
          cover: null,
          status: _text('Ongoing'),
        ),
      ),
      throwsUnsupportedError,
    );
  });

  test('schema option fan-out observes whole-result nodes despite valid local declarations', () {
    // Root/sections/sorts=3, section map/id/label-map/text/kind/fields=6,
    // each field map/id/label-map/text/kind/options=6 and each option
    // map/id/label-map/text=4: 9 + 8*(6+311*4) =10009.
    final rawFields = <Object?>[
      for (var field = 0; field < 8; field++)
        {
          'id': 'f$field',
          'label': {'en': 'Field'},
          'kind': 'singleChoice',
          'options': [
            for (var option = 0; option < 311; option++)
              {
                'id': 'o$option',
                'label': {'en': 'Action'},
              },
          ],
        },
    ];
    final raw = {
      'sections': [
        {
          'id': 's',
          'label': {'en': 'Section'},
          'kind': 'basic',
          'fields': rawFields,
        },
      ],
      'sorts': <Object?>[],
    };
    final typed = SourceSearchSchema(
      sections: [
        SearchSection(
          id: 's',
          label: _text('Section'),
          kind: SearchSectionKind.basic,
          fields: [
            for (var field = 0; field < 8; field++)
              SingleChoiceField(
                id: 'f$field',
                label: _text('Field'),
                options: [
                  for (var option = 0; option < 311; option++)
                    ChoiceOption(id: 'o$option', label: _text('Action')),
                ],
              ),
          ],
        ),
      ],
    );
    expect(
      () => SourceApiV1Codec.canonicalizeMethodResult('getSearchSchema', raw),
      _codecCode('json.json.too_many_nodes'),
    );
    expect(() => SourceApiV1Codec.decodeSearchSchema(raw), _codecCode('json.json.too_many_nodes'));
    expect(() => SourceApiV1Codec.encodeSearchSchema(typed), _codecCode('json.too_many_nodes'));
  });

  test('raw access failures retain their identity rather than becoming codec violations', () {
    final failure = StateError('provider collection access failed');
    for (final materialize in [false, true]) {
      final raw = {
        ..._minimumDetails(),
        'altNames': _FailingNames(failure),
      };
      expect(
        () => materialize
            ? SourceApiV1Codec.decodeTitleDetails(raw)
            : SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw),
        throwsA(same(failure)),
      );
    }
  });
}

Map<String, (Object?, Object)> _fixtureValues() {
  final english = LocaleTag.tryParse('en')!;
  final title = LocalizedText({english: 'Minimal Title'});
  final preview = SourceTitlePreview(
    id: SourceTitleId('minimal-title'),
    title: title,
    cover: SourceCover(thumbnailUrl: Uri.parse('https://example.com/minimal.jpg')),
    status: _text('Ongoing'),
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
          'author': const TextValue('Fixture Author'),
          'chapters': NumberValue(0),
          'completed': const BooleanValue(false),
          'edition': SingleChoiceValue('regular'),
          'tags': MultiChoiceValue(
            positiveMode: PositiveMatchMode.all,
            included: ['action-local', 'staff'],
            excluded: ['finished-local'],
          ),
          'years': RangeValue(max: 2026),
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
        status: _text('Finished'),
        type: _text('Manga'),
        altNames: const ['Minimal', '星の別名', 'Другое имя'],
        chapters: 1,
        rating: 8.5,
        releasedAt: DateTime.parse('2024-01-01T00:00:00.000Z'),
        genres: [_text('Action')],
        categories: [_text('Full color')],
        authors: const ['Fixture Author'],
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
        TextField(
          id: 'author',
          label: _text('Author'),
          defaultValue: const TextValue('Fixture Author'),
        ),
        SingleChoiceField(
          id: 'edition',
          label: _text('Edition'),
          options: [
            ChoiceOption(id: 'regular', label: _text('Regular')),
            ChoiceOption(id: 'manga-local', label: _text('Manga')),
          ],
          defaultValue: SingleChoiceValue('regular'),
        ),
        MultiChoiceField(
          id: 'tags',
          label: _text('Tags'),
          defaultPositiveMode: PositiveMatchMode.all,
          allowExclusion: true,
          options: [
            ChoiceOption(id: 'action-local', label: _text('Action')),
            ChoiceOption(id: 'color-local', label: _text('Full color')),
            ChoiceOption(id: 'finished-local', label: _text('Finished')),
            ChoiceOption(id: 'staff', label: _text('Staff')),
          ],
          defaultValue: MultiChoiceValue(
            positiveMode: PositiveMatchMode.all,
            included: ['staff'],
            excluded: ['finished-local'],
          ),
        ),
      ],
    ),
    SearchSection(
      id: 'advanced',
      label: _text('Advanced'),
      kind: SearchSectionKind.advanced,
      fields: [
        NumberField(
          id: 'chapters',
          label: _text('Chapters'),
          min: 0,
          integerOnly: true,
          defaultValue: NumberValue(0),
        ),
        BooleanField(
          id: 'completed',
          label: _text('Completed'),
          defaultValue: const BooleanValue(false),
        ),
        RangeField(
          id: 'years',
          label: _text('Years'),
          max: 2100,
          integerOnly: true,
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
  'status': {'en': 'Ongoing'},
  'type': {'en': 'Manga'},
  'altNames': [],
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
    'altNames': names,
  };
  final missing = targetBytes - utf8.encode(jsonEncode(document)).length;
  names[names.length - 1] = 'z' * missing;
  return document;
}

final class _OversizedLazyContinuation extends ListBase<Object?> {
  int reads = 0;
  final String _chunk = 'a' * 1024;

  @override
  int get length => 64;

  @override
  set length(int value) => throw UnsupportedError('fixed fixture');

  @override
  Object? operator [](int index) {
    reads += 1;
    return _chunk;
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

Map<String, Object?> _nodeBoundaryRequest(int tail) => {
  'values': {
    for (var field = 0; field < 39; field++)
      'f$field': {
        'kind': 'multiChoice',
        'positiveMode': 'any',
        'included': [for (var index = 0; index < (field == 38 ? tail : 256); index++) 'o$index'],
        'excluded': <Object?>[],
      },
  },
};

SourceSearchRequest _typedNodeBoundaryRequest(int tail) => SourceSearchRequest(
  values: {
    for (var field = 0; field < 39; field++)
      'f$field': MultiChoiceValue(
        positiveMode: PositiveMatchMode.any,
        included: [for (var index = 0; index < (field == 38 ? tail : 256); index++) 'o$index'],
      ),
  },
);

const _budgetLocales = [
  'en',
  'ru',
  'de',
  'fr',
  'es',
  'it',
  'pt',
  'nl',
  'pl',
  'uk',
  'cs',
  'sk',
  'hu',
  'ro',
  'bg',
  'hr',
  'sr',
  'sl',
  'da',
  'sv',
  'no',
  'fi',
  'et',
  'lv',
  'lt',
  'el',
  'tr',
  'ar',
  'he',
  'ja',
  'ko',
  'zh',
];

List<Object?> _resultNodeContinuation(int tail) => [
  for (var group = 0; group < 6; group++) List<Object?>.filled(1000, 0),
  List<Object?>.filled(tail, 0),
];

Map<String, Object?> _nodeBoundaryResult(int tail) => {
  'items': [
    for (var index = 0; index < 100; index++)
      {
        'id': 't$index',
        'title': {for (final locale in _budgetLocales) locale: 'Title'},
        'cover': null,
        'status': {'en': 'Ongoing'},
      },
  ],
  'nextContinuation': _resultNodeContinuation(tail),
};

SourceSearchResult _typedNodeBoundaryResult(int tail) => SourceSearchResult(
  items: [
    for (var index = 0; index < 100; index++)
      SourceTitlePreview(
        id: SourceTitleId('t$index'),
        title: LocalizedText({
          for (final locale in _budgetLocales) LocaleTag.tryParse(locale)!: 'Title',
        }),
        cover: null,
        status: _text('Ongoing'),
      ),
  ],
  nextContinuation: _resultNodeContinuation(tail),
);

Matcher _codecCode(String code) => throwsA(
  isA<SourceApiV1CodecException>().having((error) => error.code, 'code', code),
);

final class _ChangingNameLength extends ListBase<Object?> {
  _ChangingNameLength({this.initial = 64, this.next = 65});
  final int initial;
  final int next;
  int lengthReads = 0;
  int reads = 0;
  @override
  int get length => ++lengthReads == 1 ? initial : next;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  Object? operator [](int index) {
    reads++;
    throw StateError('Cardinality must reject before reading names.');
  }

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}

final class _SingleReadNames extends ListBase<Object?> {
  _SingleReadNames({this.grows = false});
  final bool grows;
  int reads = 0;
  @override
  int get length => grows && reads > 0 ? 2 : 1;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  Object? operator [](int index) {
    reads++;
    if (reads > 1) throw StateError('Names were read twice.');
    return 'First';
  }

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}

final class _FailingNames extends ListBase<Object?> {
  _FailingNames(this.failure);
  final StateError failure;
  @override
  int get length => 1;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  Object? operator [](int index) => throw failure;
  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}
