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

  test('host count ceilings reject before reading oversized semantic collections', () {
    final items = _UnreadableSearchItems();
    final customFilters = _UnreadableCustomFilters();

    expect(
      () => SourceApiV1Codec.canonicalizeMethodResult('search', {'items': items}),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(items.reads, 0);
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
        'customFilters': customFilters,
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(customFilters.keyReads, 0);
  });

  test('canonical capture rechecks mutable semantic ceilings before retaining values', () {
    final types = _ChangingTaxonomyList();
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'filters': {
          'types': types,
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(types.itemReads, 1);

    final customFilters = _ChangingCustomFilters();
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
        'customFilters': customFilters,
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(customFilters.keyReads, 2);
  });

  test('canonical capture stops aggregate custom-filter retention at the API budget', () {
    final customFilters = _AggregateCustomFilters();
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
        'customFilters': customFilters,
      }),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(customFilters.valueReads, lessThan(_AggregateCustomFilters.maxEntries));
  });

  test('canonical capture applies a grown branch ceiling before retaining its values', () {
    final customFilters = _GrowingCustomFilters();
    final request = <String, Object?>{
      'filters': <String, Object?>{
        'types': <Object?>[],
        'statuses': <Object?>[],
        'genres': <Object?>[],
        'categories': <Object?>[],
      },
      'customFilters': customFilters,
    };

    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', request),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'customFilters.too_many',
        ),
      ),
    );
    expect(customFilters.valueReads, 0);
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

  test('direct encoders bound the emitted continuation after borrowed values change', () {
    final requestContinuation = _MutatingContinuation(16381);
    final resultContinuation = _MutatingContinuation(16381);
    final request = SourceSearchRequest(continuation: requestContinuation);
    final result = SourceSearchResult(items: const [], nextContinuation: resultContinuation);

    for (final encode in <Object? Function()>[
      () => SourceApiV1Codec.encodeSearchRequest(request),
      () => SourceApiV1Codec.encodeSearchResult(result),
    ]) {
      expect(
        encode,
        throwsA(
          isA<SourceApiV1CodecException>().having(
            (error) => error.code,
            'code',
            'json.json.serialized_too_large',
          ),
        ),
      );
    }
    expect(requestContinuation.reads, 3);
    expect(resultContinuation.reads, 3);

    final exactRequest = _MutatingContinuation(16380);
    final exactResult = _MutatingContinuation(16380);
    final encodedRequest = SourceApiV1Codec.encodeSearchRequest(
      SourceSearchRequest(continuation: exactRequest),
    );
    final encodedResult = SourceApiV1Codec.encodeSearchResult(
      SourceSearchResult(items: const [], nextContinuation: exactResult),
    );
    expect(utf8.encode(jsonEncode(encodedRequest['continuation'])).length, 16384);
    expect(utf8.encode(jsonEncode(encodedResult['nextContinuation'])).length, 16384);
    expect(exactRequest.reads, 3);
    expect(exactResult.reads, 3);
  });

  test('accepts exact API request budget and rejects one-over before wire encoding', () {
    const expectedApiBudget = 260876;
    const expectedWireCeiling = 262144;
    expect(SourceApiV1Codec.maxRequestBytes, expectedApiBudget);
    final custom = _customFiltersForEncodedRequestBytes(expectedApiBudget);
    final exact = SourceApiV1Codec.encodeSearchRequest(SourceSearchRequest(customFilters: custom));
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

    final names = (raw['altNames']! as Map<String, Object?>)['en']! as List<Object?>;
    names[names.length - 1] = '${names.last}a';
    expect(
      () => SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw),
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

  test('normalization growth is checked against the final request wire budget', () {
    const budget = 260876; // Wire-v1 request metadata occupies 1,268 bytes.
    Map<String, Object?> request(int target) {
      final custom = _customFiltersForEncodedRequestBytes(target - 5);
      final raw = <String, Object?>{
        'filters': {
          'types': ['x'],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
        'customFilters': custom,
      };
      final tail = custom['tail']! as String;
      custom['tail'] = tail + ('z' * (target - utf8.encode(jsonEncode(raw)).length));
      return raw;
    }

    final accepted = request(budget - 4);
    expect(utf8.encode(jsonEncode(accepted)).length, budget - 4);
    final canonical = SourceApiV1Codec.canonicalizeMethodParams('search', accepted);
    expect(utf8.encode(jsonEncode(canonical)).length, budget);
    expect(((canonical! as Map<String, Object?>)['filters']! as Map<String, Object?>)['types'], [
      'other',
    ]);

    final overflow = request(budget);
    expect(utf8.encode(jsonEncode(overflow)).length, budget);
    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', overflow),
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
              'filters': {
                'types': <Object?>[],
                'statuses': <Object?>[],
                'genres': <Object?>[],
                'categories': <Object?>[],
              },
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
              'filters': {
                'types': <Object?>[],
                'statuses': <Object?>[],
                'genres': <Object?>[],
                'categories': <Object?>[],
              },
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

  test('canonical snapshots reapply the captured continuation ceiling', () {
    final continuation = _ChangingContinuation();

    expect(
      () => SourceApiV1Codec.canonicalizeMethodParams('search', {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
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

    final searchResult = SourceSearchResult(items: _ChangingIdentityList(preview));
    expect(
      () => SourceApiV1Codec.encodeSearchResult(searchResult),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'search.items.duplicate',
        ),
      ),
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

    final option = SourceCustomFilterOption(id: 'english', label: title);
    final schemaWithChangingFilters = SourceSearchSchema(
      customFilters: _ChangingIdentityList(
        SourceCustomFilter(id: 'language', label: title, kind: SourceCustomFilterKind.text),
      ),
    );
    expect(
      () => SourceApiV1Codec.encodeSearchSchema(schemaWithChangingFilters),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'custom_filters.duplicate',
        ),
      ),
    );

    final schemaWithChangingOptions = SourceSearchSchema(
      customFilters: [
        SourceCustomFilter(
          id: 'language',
          label: title,
          kind: SourceCustomFilterKind.select,
          options: _ChangingIdentityList(option),
        ),
      ],
    );
    expect(
      () => SourceApiV1Codec.encodeSearchSchema(schemaWithChangingOptions),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'custom_filter.option.duplicate',
        ),
      ),
    );
  });

  test('direct DTO encoders enforce the changed emitted item ceiling', () {
    final locale = LocaleTag.tryParse('en')!;
    final title = LocalizedText({locale: 'Title'});
    SourceTitlePreview preview(int index) => SourceTitlePreview(
      id: SourceTitleId('title-$index'),
      title: title,
      cover: null,
      status: TitleStatus.ongoing,
    );
    final emitted = <SourceTitlePreview>[
      for (var index = 0; index <= 100; index += 1) preview(index),
    ];
    final result = SourceSearchResult(
      items: _ChangingEmissionList(emitted.take(100).toList(), emitted),
    );

    expect(
      () => SourceApiV1Codec.encodeSearchResult(result),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'search.items.too_many',
        ),
      ),
    );
  });

  test('home and schema encoders enforce changed emitted collection ceilings', () {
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
    SourceCustomFilter filter(int index) => SourceCustomFilter(
      id: 'filter-$index',
      label: title,
      kind: SourceCustomFilterKind.text,
    );
    SourceCustomFilterOption option(int index) =>
        SourceCustomFilterOption(id: 'option-$index', label: title);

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

    final filters = <SourceCustomFilter>[
      for (var index = 0; index <= 64; index += 1) filter(index),
    ];
    expect(
      () => SourceApiV1Codec.encodeSearchSchema(
        SourceSearchSchema(
          customFilters: _ChangingEmissionList(filters.take(64).toList(), filters),
        ),
      ),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'custom_filters.too_many',
        ),
      ),
    );

    final options = <SourceCustomFilterOption>[
      for (var index = 0; index <= 256; index += 1) option(index),
    ];
    expect(
      () => SourceApiV1Codec.encodeSearchSchema(
        SourceSearchSchema(
          customFilters: [
            SourceCustomFilter(
              id: 'language',
              label: title,
              kind: SourceCustomFilterKind.select,
              options: _ChangingEmissionList(options.take(256).toList(), options),
            ),
          ],
        ),
      ),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'custom_filter.options.too_many',
        ),
      ),
    );
  });

  test('encoders reject post-construction collection changes before reading items', () {
    final items = _DeferredOversizedPreviews();
    final result = SourceSearchResult(items: items);
    items.oversized = true;

    expect(
      () => SourceApiV1Codec.encodeSearchResult(result),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    expect(items.reads, 0);

    final types = <TitleType>[TitleType.manga];
    final schema = SourceSearchSchema(types: types);
    types.add(TitleType.manga);
    expect(
      () => SourceApiV1Codec.encodeSearchSchema(schema),
      throwsA(isA<SourceApiV1CodecException>()),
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

final class _UnreadableSearchItems extends ListBase<Object?> {
  int reads = 0;

  @override
  int get length => 101;

  @override
  set length(int value) => throw UnsupportedError('immutable fixture');

  @override
  Object? operator [](int index) {
    reads += 1;
    throw StateError('Semantic count limits must run before ownership copying.');
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('immutable fixture');
  }
}

final class _UnreadableCustomFilters extends MapBase<Object?, Object?> {
  int keyReads = 0;

  @override
  int get length => 65;

  @override
  Iterable<Object?> get keys {
    keyReads += 1;
    throw StateError('Semantic count limits must run before reading map keys.');
  }

  @override
  Object? operator [](Object? key) => throw StateError('Values must not be read.');

  @override
  void operator []=(Object? key, Object? value) {
    throw UnsupportedError('immutable fixture');
  }

  @override
  void clear() => throw UnsupportedError('immutable fixture');

  @override
  Object? remove(Object? key) => throw UnsupportedError('immutable fixture');
}

final class _ChangingTaxonomyList extends ListBase<Object?> {
  bool oversized = false;
  int itemReads = 0;

  @override
  int get length => oversized ? 1001 : 1;

  @override
  Iterator<Object?> get iterator => _ChangingTaxonomyIterator(this);

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    itemReads += 1;
    return 'manga';
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingTaxonomyIterator implements Iterator<Object?> {
  _ChangingTaxonomyIterator(this._source);

  final _ChangingTaxonomyList _source;
  var _position = 0;

  @override
  Object? get current => _position == 1 ? 'manga' : null;

  @override
  bool moveNext() {
    if (_position == 0) {
      _position = 1;
      _source.itemReads += 1;
      return true;
    }
    if (_position == 1) {
      _position = 2;
      _source.oversized = true;
    }
    return false;
  }
}

final class _ChangingCustomFilters extends MapBase<Object?, Object?> {
  var _lengthReads = 0;
  int keyReads = 0;

  @override
  int get length => ++_lengthReads == 1 ? 64 : 65;

  @override
  Iterable<Object?> get keys {
    keyReads += 1;
    return List<Object?>.generate(64, (index) => 'filter$index');
  }

  @override
  Object? operator [](Object? key) => const {'value': 'fixture'};

  @override
  void operator []=(Object? key, Object? value) {
    throw UnsupportedError('immutable fixture');
  }

  @override
  void clear() => throw UnsupportedError('immutable fixture');

  @override
  Object? remove(Object? key) => throw UnsupportedError('immutable fixture');
}

final class _AggregateCustomFilters extends MapBase<Object?, Object?> {
  static const maxEntries = 64;
  int valueReads = 0;

  @override
  int get length => maxEntries;

  @override
  Iterable<Object?> get keys => List<Object?>.generate(maxEntries, (index) => 'filter$index');

  @override
  Object? operator [](Object? key) {
    valueReads += 1;
    return 'a' * 8192;
  }

  @override
  void operator []=(Object? key, Object? value) {
    throw UnsupportedError('immutable fixture');
  }

  @override
  void clear() => throw UnsupportedError('immutable fixture');

  @override
  Object? remove(Object? key) => throw UnsupportedError('immutable fixture');
}

final class _GrowingCustomFilters extends MapBase<Object?, Object?> {
  var _grown = false;
  int valueReads = 0;

  @override
  int get length => _grown ? PluginProtocolLimits.maxCollectionLength : 64;

  @override
  Iterable<Object?> get keys {
    final length = this.length;
    _grown = true;
    return List<Object?>.generate(length, (index) => 'filter$index');
  }

  @override
  Object? operator [](Object? key) {
    valueReads += 1;
    return 'a' * 8192;
  }

  @override
  void operator []=(Object? key, Object? value) {
    throw UnsupportedError('immutable fixture');
  }

  @override
  void clear() => throw UnsupportedError('immutable fixture');

  @override
  Object? remove(Object? key) => throw UnsupportedError('immutable fixture');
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

final class _MutatingContinuation extends ListBase<Object?> {
  _MutatingContinuation(this._emittedLength);

  final int _emittedLength;
  int reads = 0;

  @override
  int get length => 1;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    reads += 1;
    return reads <= 2 ? 'before' : 'a' * _emittedLength;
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

final class _DeferredOversizedPreviews extends ListBase<SourceTitlePreview> {
  bool oversized = false;
  int reads = 0;

  @override
  int get length => oversized ? 101 : 0;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  SourceTitlePreview operator [](int index) {
    reads += 1;
    throw StateError('Current semantic ceiling must reject before item reads.');
  }

  @override
  void operator []=(int index, SourceTitlePreview value) {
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
