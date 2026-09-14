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

  test('decodes every independent frozen fixture to its public DTO kind', () {
    const expectedParamTypes = <String, Type?>{
      'getSearchSchema': null,
      'search': SourceSearchRequest,
      'getTitle': SourceTitleId,
      'getHome': null,
      'getInitialReadUrl': SourceTitleId,
    };
    const expectedResultTypes = <String, Type>{
      'getSearchSchema': SourceSearchSchema,
      'search': SourceSearchResult,
      'getTitle': SourceTitleDetails,
      'getHome': SourceHome,
      'getInitialReadUrl': Uri,
    };
    for (final method in SourceApiV1Codec.methodNames) {
      final fixture = fixtures[method]! as Map<String, Object?>;
      final params = SourceApiV1Codec.decodeMethodParams(method, fixture['params']);
      final result = SourceApiV1Codec.decodeMethodResult(method, fixture['result']);
      expect(params?.runtimeType, expectedParamTypes[method], reason: '$method params');
      if (expectedResultTypes[method] == Uri) {
        expect(result, isA<Uri>(), reason: '$method result');
      } else {
        expect(result.runtimeType, expectedResultTypes[method], reason: '$method result');
      }
    }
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

  test('enforces literal ID, safe-integer, and continuation boundaries symmetrically', () {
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
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('accepts exact API request budget and rejects one-over before wire encoding', () {
    const expectedApiBudget = 260876;
    const expectedWireCeiling = 262144;
    expect(SourceApiV1Codec.maxRequestBytes, expectedApiBudget);
    final custom = _customFiltersForEncodedRequestBytes(expectedApiBudget);
    final exact = SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(customFilters: custom));
    final wireRequest = PluginInvocationRequestV1(
      invocationId: r'\' * 128,
      pluginId: r'\' * 253,
      pluginVersion: r'\' * 128,
      pluginApiVersion: 9007199254740991,
      method: 'm' * 128,
      params: exact,
    );
    expect(utf8.encode(jsonEncode(exact)).length, expectedApiBudget);
    expect(utf8.encode(jsonEncode(wireRequest.toJson())).length, expectedWireCeiling);

    final oneOver = Map<String, Object?>.of(custom);
    oneOver['tail'] = '${oneOver['tail']}a';
    expect(
      () => SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(customFilters: oneOver)),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('accepts exact API result budget and reserves the full wire success envelope', () {
    const expectedApiBudget = 262121;
    const expectedWireCeiling = 262144;
    expect(SourceApiV1Codec.maxResultBytes, expectedApiBudget);
    final raw = _titleResultForEncodedBytes(expectedApiBudget);

    final exact = SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw);
    final wireResponse = PluginInvocationResponseV1.success(exact);

    expect(utf8.encode(jsonEncode(exact)).length, expectedApiBudget);
    expect(utf8.encode(jsonEncode(wireResponse.toJson())).length, expectedWireCeiling);
    expect(
      () => (exact! as Map<String, Object?>)['late'] = true,
      throwsUnsupportedError,
    );

    final names = (raw['altNames']! as Map<String, Object?>)['en']! as List<Object?>;
    names[names.length - 1] = '${names.last}a';
    expect(
      () => SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw),
      throwsA(isA<SourceApiV1CodecException>()),
    );
  });

  test('canonical params retain one immutable snapshot for the worker boundary', () {
    final nested = <String, Object?>{
      'filters': <String, Object?>{
        'types': <Object?>[],
        'statuses': <Object?>[],
        'genres': <Object?>[],
        'categories': <Object?>[],
      },
      'customFilters': <String, Object?>{
        'language': <String, Object?>{'value': 'before'},
      },
    };

    final canonical = SourceApiV1Codec.canonicalizeMethodParams('search', nested)!;
    ((nested['customFilters']! as Map<String, Object?>)['language']!
            as Map<String, Object?>)['value'] =
        'after';

    expect(
      ((canonical as Map<String, Object?>)['customFilters']! as Map<String, Object?>)['language'],
      {'value': 'before'},
    );
    expect(
      () => (canonical['customFilters']! as Map<String, Object?>)['late'] = true,
      throwsUnsupportedError,
    );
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
      SourceSearchSchema(
        types: const [TitleType.manga, TitleType.oneshot],
        statuses: const [TitleStatus.ongoing, TitleStatus.finished],
        genres: const [TitleGenre.action],
        categories: const [TitleCategory.fullColor],
        sorts: const [SourceSort.relevance, SourceSort.updated],
        yearRange: SourceIntRange(min: 1900, max: 2100),
      ),
    ),
    'search': (
      SourceSearchRequest(
        query: 'minimal',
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

Map<String, Object?> _customFiltersForEncodedRequestBytes(int targetBytes) {
  final custom = <String, Object?>{
    for (var index = 0; index < 4; index += 1) 'filter$index': '$index:${'a' * 49998}',
    'tail': '',
  };
  final document = <String, Object?>{
    'filters': {
      'types': <Object?>[],
      'statuses': <Object?>[],
      'genres': <Object?>[],
      'categories': <Object?>[],
    },
    'customFilters': custom,
  };
  final missing = targetBytes - utf8.encode(jsonEncode(document)).length;
  custom['tail'] = 'z' * missing;
  return custom;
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
