import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_bounded_json_bridge.dart';
import 'package:plugin_runtime_d4rt/src/generated/sdk_source.dart';
import 'package:test/test.dart';

void main() {
  test('complete eighteen-field title details reach the executor consumer through D4rt', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => SourceTitleDetails(
    id: id, title: _text('Title'), cover: SourceCover(originalUrl: Uri.parse('https://example.com/cover')),
    status: _text('Ongoing'), type: _text('Manga'),
    altNames: {LocaleTag.tryParse('en')!: ['Alternate']},
    chapters: 1, views: 2, volumes: 3, favorites: 4, rating: 5.5, scoredBy: 6,
    releasedAt: DateTime.utc(2020), endedAt: DateTime.utc(2021),
    genres: [_text('Action')], categories: [_text('Full color')],
    authors: ['Author'], description: _text('Description'),
  );
}
LocalizedText _text(String value) => LocalizedText({LocaleTag.tryParse('en')!: value});
''';
    final response = await _invoke(source, method: 'getTitle', params: 'full-details');
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    final details = response.result! as Map;
    expect(details, hasLength(18));
    expect(details['id'], 'full-details');
    expect(details['description'], {'en': 'Description'});
    expect(details['endedAt'], '2021-01-01T00:00:00.000Z');
  });

  test(
    'interpreted numeric domains preserve one-sided selections and reject fractional integers',
    () async {
      const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema(sections: [
    SearchSection(id: 's', label: _text(), kind: SearchSectionKind.basic, fields: [
      RangeField(id: 'years', label: _text(), min: 0, max: 10, integerOnly: true, defaultValue: RangeValue(max: 5.0)),
      NumberField(id: 'chapters', label: _text(), min: 0, integerOnly: true),
      RangeField(id: 'rating', label: _text(), min: 0, max: 10),
    ]),
  ]);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    try { SearchSchemaValidator.validateRequest(await getSearchSchema(), request); }
    on SearchSelectionException { throw const SourceInvalidRequestException(); }
    final years = request.values['years'] as RangeValue?;
    final rating = request.values['rating'] as RangeValue?;
    return SourceSearchResult(items: [], nextContinuation: <String, Object?>{
      if (years != null && years.min != null) 'min': years.min,
      if (years != null && years.max != null) 'max': years.max,
      if (rating != null) 'rating': rating.min,
    });
  }
}
LocalizedText _text() => LocalizedText({LocaleTag.tryParse('en')!: 'Numeric'});
''';
      final schema = await _invoke(source, method: 'getSearchSchema');
      expect(schema.isSuccess, isTrue, reason: schema.error?.code);
      for (final bounds in [
        {'min': 0.0},
        {'max': 10.0},
        {'min': 0, 'max': 10},
      ]) {
        final response = await _invoke(
          source,
          method: 'search',
          params: {
            'values': {
              'years': {'kind': 'range', ...bounds},
              'rating': {'kind': 'range', 'min': 1.5},
              'chapters': {'kind': 'number', 'value': 0.0},
            },
          },
        );
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        expect((response.result! as Map)['nextContinuation'], {...bounds, 'rating': 1.5});
      }
      for (final value in [
        {
          'years': {'kind': 'range', 'min': 0.5},
        },
        {
          'chapters': {'kind': 'number', 'value': 0.5},
        },
      ]) {
        final response = await _invoke(source, method: 'search', params: {'values': value});
        expect(response.error?.code, 'source.invalid_request');
      }
      final empty = await _invoke(
        source,
        method: 'search',
        params: {'values': <String, Object?>{}},
      );
      expect(empty.isSuccess, isTrue, reason: empty.error?.code);
      expect((empty.result! as Map)['nextContinuation'], isEmpty);
    },
  );
  test(
    'trusted facade preserves exact/+1 native bytes nodes depth and collection defenses',
    () async {
      expect(await _run(_boundaries), {
        'bytes': 262144,
        'nextByte': 'json.serialized_too_large',
        'nodes': 10000,
        'nextNode': 'json.too_many_nodes',
        'depth': 32,
        'nextDepth': 'json.too_deep',
        'collection': 1000,
        'nextCollection': 'json.collection_too_large',
        'stringBytes': 65538,
        'nextString': 'json.string_too_large',
        'utf8': [5, 2, 4, 3, 4],
        'integer': 9007199254740991,
        'nextInteger': 'json.integer_not_js_safe',
        'cycle': 'json.cycle',
        'aliasNodes': 5,
        'ownedValue': 1,
        'builderBytes': 18,
        'builderNodes': 4,
        'builderDepth': 1,
        'sealed': true,
        'nestedChild': 'json.collection_too_large',
      });
    },
  );
  test('raw author access cannot acquire a native codec or forge accounting', () async {
    await expectLater(
      _run("Object? main() => __shingaBoundedJson('builder', [262144, 262144, 32]);"),
      throwsA(
        isA<RuntimeError>().having(
          (error) => error.toString(),
          'reject',
          contains('trusted.codec.rejected'),
        ),
      ),
    );
  });
  test('trusted hook rejects malformed arity shapes handles and elevated hard budgets', () async {
    for (final call in [
      "__shingaBoundedJson('measure')",
      "__shingaBoundedJson('measure', {})",
      "_bounded('measure', [1, 262145, 32, null])",
      "_bounded('object.finish', [1])",
      "_bounded('unknown', [])",
      "__shingaBoundedJson('measure', [1, 262144, 32, null], forged: true)",
    ]) {
      final source =
          '${apiV1SdkSources[D4rtBoundedJsonBridge.libraryUri]}\nObject? main() => $call;';
      await expectLater(
        _run(source, library: D4rtBoundedJsonBridge.libraryUri),
        throwsA(
          isA<RuntimeError>().having(
            (error) => error.toString(),
            'reject',
            contains('trusted.codec.rejected'),
          ),
        ),
        reason: call,
      );
    }
  });
  test(
    'direct native codec calls are terminal and cannot mint a builder through author catch',
    () async {
      const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    try { __shingaBoundedJson('builder', [262144, 262144, 32]); } catch (_) {}
    return SourceSearchResult(items: []);
  }
}
''';
      final result = await _invoke(
        source,
        method: 'search',
        params: {'values': <String, Object?>{}},
      );
      expect(result.error?.category, PluginErrorCategory.protocolViolation);
      expect(result.error?.code, 'host_call.protocol_invalid');
    },
  );

  test(
    'source title identity1024 survives actual D4rt while1025 and local IDs stay bounded',
    () async {
      const source = r'''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => SourceTitleDetails(
    id: id, title: _label(), cover: null);
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: [
    SourceTitlePreview(id: SourceTitleId(request.query ?? ('é' * 512)),
      title: _label(), cover: null),
  ]);
  Future<Uri> getInitialReadUrl(SourceTitleId id) async =>
    Uri.parse('https://example.com/read/${Uri.encodeComponent(id.value)}/main');
}
LocalizedText _label() => LocalizedText({LocaleTag.tryParse('ru')!: 'Название'});
''';
      final exact = 'é' * 512;
      final details = await _invoke(source, method: 'getTitle', params: exact);
      expect(details.isSuccess, isTrue, reason: details.error?.code);
      expect((details.result! as Map<String, Object?>)['id'], exact);
      final search = await _invoke(
        source,
        method: 'search',
        params: {'values': <String, Object?>{}},
      );
      expect(search.isSuccess, isTrue, reason: search.error?.code);
      final items = (search.result! as Map<String, Object?>)['items']! as List<Object?>;
      expect((items.single! as Map<String, Object?>)['id'], exact);
      final over = await _invoke(source, method: 'getTitle', params: '${exact}a');
      expect(over.error?.code, 'api.params_invalid');
      final constructor = await _invoke(
        source,
        method: 'search',
        params: {
          'query': '${exact}a',
          'values': <String, Object?>{},
        },
      );
      expect(constructor.error?.code, 'plugin.exception');
      final special = '< > % / ? # 😀 ${'x' * 158}';
      final reader = await _invoke(source, method: 'getInitialReadUrl', params: special);
      expect(reader.isSuccess, isTrue, reason: reader.error?.code);
      expect(reader.result, 'https://example.com/read/${Uri.encodeComponent(special)}/main');
    },
  );

  test('math imports cannot replace numeric constructor bounds with native functions', () async {
    const source = '''
import 'dart:math';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema(sections: [
    SearchSection(id: 's', label: _label(), kind: SearchSectionKind.basic, fields: [
      NumberField(id: 'number', label: _label(), min: 0, max: 9999),
      RangeField(id: 'range', label: _label(), min: 1, max: 10),
    ]),
  ]);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final range = RangeValue(min: 0, max: max(1, 2));
    return SourceSearchResult(items: [], nextContinuation: {'min': range.min, 'max': range.max});
  }
}
LocalizedText _label() => LocalizedText({LocaleTag.tryParse('ru')!: 'Границы'});
''';
    final schema = await _invoke(source, method: 'getSearchSchema');
    expect(schema.isSuccess, isTrue, reason: schema.error?.code);
    final sections = (schema.result! as Map<String, Object?>)['sections']! as List<Object?>;
    final fields = (sections.single! as Map<String, Object?>)['fields']! as List<Object?>;
    expect((fields.first! as Map<String, Object?>)['min'], 0);
    expect((fields.first! as Map<String, Object?>)['max'], 9999);
    final result = await _invoke(source, method: 'search', params: {'values': <String, Object?>{}});
    expect(result.isSuccess, isTrue, reason: result.error?.code);
    expect((result.result! as Map<String, Object?>)['nextContinuation'], {'min': 0, 'max': 2});
  });

  test('HTTP profile support does not imply installation authority', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    var code = '';
    try {
      await context.http.request(method: 'QUERY', url: Uri.parse('https://api.example.com/'), responseKind: SourceHttpResponseKind.text, body: SourceHttpBody.text('payload'));
    } on SourceHttpException catch (error) {
      code = error.code;
    }
    return SourceSearchResult(items: [], nextContinuation: {'supported': context.runtimeInfo.capabilities.contains('http'), 'code': code});
  }
}
''';
    final result = await _invoke(source, method: 'search', params: {'values': <String, Object?>{}});
    expect(result.isSuccess, isTrue, reason: result.error?.code);
    expect(result.result, {
      'items': <Object?>[],
      'nextContinuation': {'supported': true, 'code': 'http.denied'},
    });
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('short injected cooperative timeout terminates interpreted asynchronous work', () async {
    const source = '''
import 'dart:async';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async {
    await Future.delayed(Duration(milliseconds: 300));
    return SourceSearchSchema();
  }
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    final result = await _invoke(
      source,
      method: 'getSearchSchema',
      policy: D4rtExecutionPolicy(maxSteps: 10000000, timeout: const Duration(milliseconds: 100)),
    );
    expect(result.error?.category, PluginErrorCategory.timeout);
    expect(result.error?.code, 'execution.d4rt_timeout');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('standard cooperative and hard ceilings permit long functions without changing steps', () {
    const standard = D4rtExecutionPolicy.defaults();
    expect(standard.timeout, const Duration(seconds: 120));
    expect(standard.maxSteps, 100000);
    expect(PluginInvocationLimits().hardDeadline, const Duration(seconds: 125));
    expect(
      () => D4rtExecutionPolicy(maxSteps: 100000, timeout: const Duration(seconds: 121)),
      throwsArgumentError,
    );
    expect(
      () => PluginInvocationLimits(hardDeadline: const Duration(seconds: 126)),
      throwsArgumentError,
    );
  });

  test('executes untouched author source through separate dispatcher and SDK modules', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
// import 'package:not_a_real_dependency/comment.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: [
    SourceTitlePreview(
      id: SourceTitleId('title-1'),
      title: LocalizedText({LocaleTag.tryParse('en')!: 'Title'}),
      cover: null,
      status: LocalizedText({LocaleTag.tryParse('en')!: 'Ongoing'}),
    ),
  ]);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  String _importLookingText() => "import 'dart:io';";
}
''';
    final response = await _invoke(
      source,
      method: 'getSearchSchema',
    );

    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {
      'sections': <Object?>[],
      'sorts': <Object?>[],
    });
    final search = await _invoke(
      source,
      method: 'search',
      params: {
        'values': <String, Object?>{},
      },
    );
    expect(search.isSuccess, isTrue, reason: search.error?.code);
    expect(search.result, {
      'items': [
        {
          'id': 'title-1',
          'title': {'en': 'Title'},
          'cover': null,
          'status': {'en': 'Ongoing'},
        },
      ],
    });
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('empty mutable author collections retain their declared model types', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async =>
      SourceSearchSchema(sections: [], sorts: []);
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final tags = request.values['tags'] as MultiChoiceValue;
    return SourceSearchResult(items: [], nextContinuation: {
      'included': tags.included, 'excluded': tags.excluded,
    });
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      SourceTitleDetails(id: id, title: LocalizedText({LocaleTag.tryParse('en')!: 'Title'}),
        cover: null, status: LocalizedText({LocaleTag.tryParse('en')!: 'Ongoing'}),
        type: LocalizedText({LocaleTag.tryParse('en')!: 'Manga'}),
        altNames: {LocaleTag.tryParse('en')!: []}, genres: [], categories: [], authors: []);
  Future<SourceHome> getHome() async => SourceHome([]);
}
''';
    final schema = await _invoke(source, method: 'getSearchSchema');
    expect(schema.isSuccess, isTrue, reason: schema.error?.code);
    expect(schema.result, {'sections': <Object?>[], 'sorts': <Object?>[]});
    final page = await _invoke(
      source,
      method: 'search',
      params: {
        'values': {
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': <Object?>[],
            'excluded': <Object?>[],
          },
        },
      },
    );
    expect(page.isSuccess, isTrue, reason: page.error?.code);
    expect(page.result, {
      'items': <Object?>[],
      'nextContinuation': {'included': <Object?>[], 'excluded': <Object?>[]},
    });
    final title = await _invoke(source, method: 'getTitle', params: 'id');
    expect(title.isSuccess, isTrue, reason: title.error?.code);
    expect((title.result! as Map<String, Object?>)['altNames'], {'en': <Object?>[]});
    final home = await _invoke(source, method: 'getHome');
    expect(home.isSuccess, isTrue, reason: home.error?.code);
    expect(home.result, {'sections': <Object?>[]});
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'without an installation, profile support remains visible while storage is denied',
    () async {
      const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    var denied = '';
    try {
      await context.storage.has('not-installed');
    } on SourceStorageException catch (error) {
      denied = error.code;
    }
    var setting = '';
    try {
      await context.settings.get<String>('not-declared');
    } on SourceSettingsException catch (error) {
      setting = error.code;
    }
    return SourceSearchResult(items: const [], nextContinuation: {
      'supported': context.runtimeInfo.capabilities.contains('storage'),
      'platform': context.runtimeInfo.platform,
      'locale': context.runtimeInfo.locale.value,
      'setting': setting,
      'storage': denied,
    });
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
      final response = await _invoke(
        source,
        method: 'search',
        params: {
          'values': <String, Object?>{},
        },
      );

      expect(response.isSuccess, isTrue, reason: response.error?.code);
      expect(response.result, {
        'items': <Object?>[],
        'nextContinuation': {
          'supported': true,
          'platform': isA<String>(),
          'locale': 'en',
          'setting': 'settings.unknown_id',
          'storage': 'capability.denied',
        },
      });
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('maps all five typed provider exceptions to exact safe outcomes', () async {
    const cases = <String, ({String method, String code})>{
      'SourceUnsupportedException': (method: 'getTitle', code: 'source.unsupported'),
      'SourceNotFoundException': (method: 'getTitle', code: 'source.not_found'),
      'SourceInvalidRequestException': (method: 'getTitle', code: 'source.invalid_request'),
      'SourceTemporarilyUnavailableException': (
        method: 'getTitle',
        code: 'source.temporarily_unavailable',
      ),
      'SourceRateLimitedException': (method: 'getTitle', code: 'source.rate_limited'),
    };
    for (final entry in cases.entries) {
      final response = await _invoke(
        _throwingSource(entry.key),
        method: entry.value.method,
        params: 'title-id',
      );
      expect(response.error?.category, PluginErrorCategory.pluginException);
      expect(response.error?.code, entry.value.code);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('optional default and generic author exception remain safe plugin outcomes', () async {
    final unsupported = await _invoke(_baseSource, method: 'getHome');
    final unsupportedReader = await _invoke(
      _baseSource,
      method: 'getInitialReadUrl',
      params: 'title-id',
    );
    final generic = await _invoke(
      _throwingSource('StateError'),
      method: 'getTitle',
      params: 'title-id',
    );

    expect(unsupported.error?.code, 'source.unsupported');
    expect(unsupported.error?.category, PluginErrorCategory.pluginException);
    expect(unsupportedReader.error?.code, 'source.unsupported');
    expect(unsupportedReader.error?.category, PluginErrorCategory.pluginException);
    expect(generic.error?.code, 'plugin.exception');
    expect(generic.error?.category, PluginErrorCategory.pluginException);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('invalid author reader output crosses the interpreted protocolViolation subset', () async {
    final source = _baseSource.replaceFirst(
      'Future<SourceSearchSchema> getSearchSchema()',
      "Future<Uri> getInitialReadUrl(SourceTitleId id) async => Uri.parse('https:/reader');\n"
          '  Future<SourceSearchSchema> getSearchSchema()',
    );
    final response = await _invoke(source, method: 'getInitialReadUrl', params: 'title-id');
    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.result_invalid');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'all five interpreted routes preserve externally specified enums and method results',
    () async {
      const cases = <String, ({Object? params, Object? result})>{
        'getSearchSchema': (
          params: null,
          result: {
            'sections': [
              {
                'id': 'basic',
                'label': {'en': 'Basic'},
                'kind': 'basic',
                'fields': [
                  {
                    'id': 'any-tags',
                    'label': {'en': 'Any'},
                    'kind': 'multiChoice',
                    'defaultPositiveMode': 'any',
                    'positiveModes': ['any'],
                    'allowExclusion': false,
                    'options': [
                      {
                        'id': 'a',
                        'label': {'en': 'A'},
                      },
                    ],
                  },
                ],
              },
              {
                'id': 'advanced',
                'label': {'en': 'Advanced'},
                'kind': 'advanced',
                'fields': [
                  {
                    'id': 'all-tags',
                    'label': {'en': 'All'},
                    'kind': 'multiChoice',
                    'defaultPositiveMode': 'all',
                    'positiveModes': ['all'],
                    'allowExclusion': true,
                    'options': [
                      {
                        'id': 'b',
                        'label': {'en': 'B'},
                      },
                    ],
                  },
                ],
              },
            ],
            'sorts': [
              {
                'id': 'order',
                'label': {'en': 'Order'},
                'directions': ['ascending', 'descending'],
              },
            ],
          },
        ),
        'search': (
          params: {
            'values': <String, Object?>{},
            'sort': {'id': 'order', 'direction': 'ascending'},
          },
          result: {'items': <Object?>[], 'nextContinuation': 'asc'},
        ),
        'getTitle': (
          params: 'fixture-title',
          result: {
            'id': 'fixture-title',
            'title': {'en': 'Title'},
            'cover': null,
            'status': {'en': 'Ongoing'},
            'type': {'en': 'Manga'},
            'altNames': <String, Object?>{},
            'genres': <Object?>[],
            'categories': <Object?>[],
            'authors': <Object?>[],
          },
        ),
        'getHome': (
          params: null,
          result: {
            'sections': [
              {
                'id': 'recommended',
                'title': {'en': 'Home'},
                'kind': 'recommended',
                'layout': 'carousel',
                'items': <Object?>[],
              },
              {
                'id': 'latest',
                'title': {'en': 'Home'},
                'kind': 'latest',
                'layout': 'grid',
                'items': <Object?>[],
              },
              {
                'id': 'popular',
                'title': {'en': 'Home'},
                'kind': 'popular',
                'layout': 'carousel',
                'items': <Object?>[],
              },
              {
                'id': 'trending',
                'title': {'en': 'Home'},
                'kind': 'trending',
                'layout': 'grid',
                'items': <Object?>[],
              },
              {
                'id': 'custom',
                'title': {'en': 'Home'},
                'kind': 'custom',
                'layout': 'carousel',
                'items': <Object?>[],
              },
            ],
          },
        ),
        'getInitialReadUrl': (
          params: 'fixture-title',
          result: 'https://example.com/read/fixture-title',
        ),
      };
      for (final entry in cases.entries) {
        final response = await _invoke(_enumSource, method: entry.key, params: entry.value.params);
        expect(response.isSuccess, isTrue, reason: '${entry.key}: ${response.error?.code}');
        expect(response.result, entry.value.result, reason: entry.key);
      }
      final descending = await _invoke(
        _enumSource,
        method: 'search',
        params: {
          'values': <String, Object?>{},
          'sort': {'id': 'order', 'direction': 'descending'},
        },
      );
      expect(descending.result, {'items': <Object?>[], 'nextContinuation': 'desc'});
      for (final spelling in ['Ascending', 'asc', 'SourceSortDirection.descending', 'future']) {
        final response = await _invoke(
          _enumSource,
          method: 'search',
          params: {
            'values': <String, Object?>{},
            'sort': {'id': 'order', 'direction': spelling},
          },
        );
        expect(response.error?.category, PluginErrorCategory.protocolViolation);
        expect(response.error?.code, 'api.params_invalid');
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test('fresh workers isolate provider instance state across invocations', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  int _calls = 0;
  Future<SourceSearchSchema> getSearchSchema() async {
    _calls += 1;
    if (_calls != 1) throw StateError('state leaked');
    return SourceSearchSchema();
  }
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';

    final first = await _invoke(source, method: 'getSearchSchema');
    final second = await _invoke(source, method: 'getSearchSchema');

    expect(first.isSuccess, isTrue, reason: first.error?.code);
    expect(second.isSuccess, isTrue, reason: second.error?.code);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('rejects oversized continuation before full traversal or worker spawn', () async {
    final continuation = _OversizedContinuation();
    var spawned = false;

    final response = await _invoke(
      _baseSource,
      method: 'search',
      params: {
        'values': <String, Object?>{},
        'continuation': continuation,
      },
      workerSpawner: (_, launch) {
        spawned = true;
        launch();
      },
    );

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.params_invalid');
    expect(continuation.reads, lessThan(continuation.length));
    expect(spawned, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('queued invocation retains the canonical nested params snapshot', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    return SourceSearchResult(
      items: const [],
      nextContinuation: (request.values['mode'] as TextValue).value,
    );
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    final scheduler = PluginInvocationScheduler(maxConcurrent: 1);
    final lease = (await scheduler.schedule('blocker')).lease!;
    final params = <String, Object?>{
      'values': {
        'mode': {'kind': 'text', 'value': 'before'},
      },
    };
    final pending = _invoke(source, method: 'search', params: params, scheduler: scheduler);
    while (scheduler.queued == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    final values = params['values']! as Map<String, Object?>;
    (values['mode']! as Map<String, Object?>)['value'] = 'after';
    lease.releaseConfirmed();

    final response = await pending;
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {'items': <Object?>[], 'nextContinuation': 'before'});
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('interpreted search observes nested immutable host views', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final options = request.values['options'] as MultiChoiceValue;
    final pages = request.continuation as Map<String, Object?>;
    return SourceSearchResult(
      items: const [],
      nextContinuation: {
        'mode': options.included.single,
        'excluded': options.excluded.single,
        'page': (pages['pages'] as List<Object?>).single,
        'sort': request.sort!.id,
      },
    );
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    final params = UnmodifiableMapView<String, Object?>({
      'values': UnmodifiableMapView<String, Object?>({
        'options': UnmodifiableMapView<String, Object?>({
          'kind': 'multiChoice',
          'positiveMode': 'any',
          'included': UnmodifiableListView<Object?>(['view']),
          'excluded': UnmodifiableListView<Object?>(['hidden']),
        }),
      }),
      'sort': UnmodifiableMapView<String, Object?>({
        'id': 'local-order',
        'direction': 'ascending',
      }),
      'continuation': UnmodifiableMapView<String, Object?>({
        'pages': List<Object?>.unmodifiable(['next']),
      }),
    });

    final response = await _invoke(source, method: 'search', params: params);
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {
      'items': <Object?>[],
      'nextContinuation': {
        'mode': 'view',
        'excluded': 'hidden',
        'page': 'next',
        'sort': 'local-order',
      },
    });
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('provider invokes a private unnamed redirecting factory', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
abstract class _Selection {
  _Selection._();
  factory _Selection() = _Selected;
  String get value;
}
final class _Selected extends _Selection {
  _Selected() : super._();
  String get value => 'from-factory';
}
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async =>
      SourceSearchResult(items: const [], nextContinuation: _Selection().value);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';

    final response = await _invoke(
      source,
      method: 'search',
      params: {
        'values': <String, Object?>{},
      },
    );
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {'items': <Object?>[], 'nextContinuation': 'from-factory'});
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('API payload container31 crosses the actual D4rt hop and32 rejects before launch', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async =>
      SourceSearchResult(items: [], nextContinuation: request.continuation);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    // Outer request/result root0, 31 continuation arrays at depths1..31,
    // and a true scalar at depth32. No self-encoder defines this oracle.
    final exact = jsonDecode('${'[' * 31}true${']' * 31}');
    final response = await _invoke(
      source,
      method: 'search',
      params: {'values': <String, Object?>{}, 'continuation': exact},
    );
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {'items': <Object?>[], 'nextContinuation': exact});
    final scheduler = PluginInvocationScheduler();
    var spawned = false;
    final rejected = await _invoke(
      source,
      method: 'search',
      scheduler: scheduler,
      params: {
        'values': <String, Object?>{},
        'continuation': jsonDecode('${'[' * 32}true${']' * 32}'),
      },
      workerSpawner: (_, launch) {
        spawned = true;
        launch();
      },
    );
    expect(rejected.error?.category, PluginErrorCategory.protocolViolation);
    expect(rejected.error?.code, 'api.params_invalid');
    expect(spawned, isFalse);
    expect(scheduler.active, 0);
    expect(scheduler.queued, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<PluginInvocationResponse> _invoke(
  String source, {
  required String method,
  Object? params,
  PluginInvocationScheduler? scheduler,
  void Function(Object? message, void Function() launch)? workerSpawner,
  D4rtExecutionPolicy policy = const D4rtExecutionPolicy.defaults(),
}) async {
  final api = PluginApiRegistry(
    adapters: const [D4rtPluginApiV1Profile()],
  );
  final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter(policy: policy)]);
  final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
  final inspector = PluginPackageInspector(
    manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
    catalog: catalog,
  );
  final package = MemoryPluginPackageReader(
    files: {
      pluginManifestPath: utf8.encode(
        jsonEncode({
          'manifestVersion': 1,
          'id': 'dev.shinga.d4rt-fixture',
          'name': 'D4rt Fixture',
          'version': '1.0.0',
          'pluginApiVersion': 1,
          'entry': 'index.dart',
        }),
      ),
      'index.dart': utf8.encode(source),
    },
  );
  final inspected = await inspector.inspect(package);
  expect(
    inspected,
    isA<ValidPluginPackage>(),
    reason: inspected.diagnostics
        .map((diagnostic) => '${diagnostic.code}: ${diagnostic.message}')
        .join('\n'),
  );
  final artifact = (inspected as ValidPluginPackage).artifact;
  final executor = PluginRuntimeExecutor(
    catalog: catalog,
    scheduler: scheduler ?? PluginInvocationScheduler(),
    currentLocale: () => LocaleTag.tryParse('en')!,
  );
  Future<PluginInvocationResponse> invoke() => executor.invoke(
    artifact: artifact,
    invocationId: 'invoke-1',
    method: method,
    params: params,
    limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 5)),
  );
  return await (workerSpawner == null
      ? invoke()
      : runZoned(
          invoke,
          zoneValues: {#pluginRuntimeWorkerSpawner: workerSpawner},
        ));
}

final class _OversizedContinuation extends ListBase<Object?> {
  int reads = 0;

  @override
  int get length => 1000;

  @override
  set length(int value) => throw UnsupportedError('immutable fixture');

  @override
  Object? operator [](int index) {
    reads += 1;
    return 'a' * 20;
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('immutable fixture');
  }
}

String _throwingSource(String exception) {
  final expression = exception == 'StateError'
      ? "throw StateError('unsafe raw detail')"
      : 'throw const $exception()';
  return _baseSource.replaceFirst(
    'throw const SourceNotFoundException()',
    expression,
  );
}

const _baseSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async { return SourceSearchSchema(); }
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';

// Author declarations and wire expectations above are maintained independently
// of descriptors, dispatcher generation, encoders and Dart enum names.
const _enumSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  LocalizedText _text(String value) => LocalizedText({LocaleTag.tryParse('en')!: value});

  Future<SourceSearchSchema> getSearchSchema() async {
    if (SearchSectionKind.fromId('basic') != SearchSectionKind.basic ||
        SearchSectionKind.fromId('advanced') != SearchSectionKind.advanced ||
        SearchSectionKind.fromId('SearchSectionKind.basic') != null ||
        PositiveMatchMode.fromId('any') != PositiveMatchMode.any ||
        PositiveMatchMode.fromId('all') != PositiveMatchMode.all ||
        PositiveMatchMode.fromId('ALL') != null) throw StateError('enum identity');
    return SourceSearchSchema(
      sections: [
        SearchSection(id: 'basic', label: _text('Basic'), kind: SearchSectionKind.basic, fields: [
          MultiChoiceField(id: 'any-tags', label: _text('Any'), defaultPositiveMode: PositiveMatchMode.any,
            options: [ChoiceOption(id: 'a', label: _text('A'))]),
        ]),
        SearchSection(id: 'advanced', label: _text('Advanced'), kind: SearchSectionKind.advanced, fields: [
          MultiChoiceField(id: 'all-tags', label: _text('All'), defaultPositiveMode: PositiveMatchMode.all,
            allowExclusion: true, options: [ChoiceOption(id: 'b', label: _text('B'))]),
        ]),
      ],
      sorts: [SortDefinition(id: 'order', label: _text('Order'),
        directions: [SourceSortDirection.ascending, SourceSortDirection.descending])],
    );
  }

  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    if (SourceSortDirection.fromId('ascending') != SourceSortDirection.ascending ||
        SourceSortDirection.fromId('descending') != SourceSortDirection.descending ||
        SourceSortDirection.fromId('asc') != null) throw StateError('enum identity');
    return SourceSearchResult(items: const [],
      nextContinuation: request.sort!.direction == SourceSortDirection.ascending ? 'asc' : 'desc');
  }

  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => SourceTitleDetails(
    id: id, title: _text('Title'), cover: null, status: _text('Ongoing'), type: _text('Manga'),
  );

  Future<SourceHome> getHome() async {
    if (SourceHomeSectionKind.fromId('recommended') != SourceHomeSectionKind.recommended ||
        SourceHomeSectionKind.fromId('latest') != SourceHomeSectionKind.latest ||
        SourceHomeSectionKind.fromId('popular') != SourceHomeSectionKind.popular ||
        SourceHomeSectionKind.fromId('trending') != SourceHomeSectionKind.trending ||
        SourceHomeSectionKind.fromId('custom') != SourceHomeSectionKind.custom ||
        SourceHomeSectionKind.fromId('future') != null ||
        SourceHomeSectionLayout.fromId('carousel') != SourceHomeSectionLayout.carousel ||
        SourceHomeSectionLayout.fromId('grid') != SourceHomeSectionLayout.grid ||
        SourceHomeSectionLayout.fromId('Grid') != null) throw StateError('enum identity');
    return SourceHome([
      SourceHomeSection(id: 'recommended', title: _text('Home'), kind: SourceHomeSectionKind.recommended, layout: SourceHomeSectionLayout.carousel, items: const []),
      SourceHomeSection(id: 'latest', title: _text('Home'), kind: SourceHomeSectionKind.latest, layout: SourceHomeSectionLayout.grid, items: const []),
      SourceHomeSection(id: 'popular', title: _text('Home'), kind: SourceHomeSectionKind.popular, layout: SourceHomeSectionLayout.carousel, items: const []),
      SourceHomeSection(id: 'trending', title: _text('Home'), kind: SourceHomeSectionKind.trending, layout: SourceHomeSectionLayout.grid, items: const []),
      SourceHomeSection(id: 'custom', title: _text('Home'), kind: SourceHomeSectionKind.custom, layout: SourceHomeSectionLayout.carousel, items: const []),
    ]);
  }

  Future<Uri> getInitialReadUrl(SourceTitleId id) async => Uri.parse('https://example.com/read/' + id.value);
}
''';
Future<Object?> _run(String source, {String library = 'package:codec_test/main.dart'}) async {
  final interpreter = D4rt();
  D4rtBoundedJsonBridge.register(interpreter, () => throw StateError('trusted.codec.rejected'));
  final sources = {...apiV1SdkSources, library: source};
  return await Future<Object?>.value(
    interpreter.execute(
          library: library,
          sources: sources,
          maxSteps: 100000,
        )
        as Object?,
  );
}

const _boundaries = r'''
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';
final codec = BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144);
String reject(Object? value) {
  try { codec.capture(value); } on PluginProtocolException catch (error) { return error.code; }
  throw StateError('invalid value admitted');
}
Object? nested(int depth) {
  Object? value = null;
  for (var i = 0; i <= depth; i++) { value = [value]; }
  return value;
}
Map<String, Object?> main() {
  final bytes = ['x' * 65536, 'x' * 65536, 'x' * 65536, 'x' * 65523];
  final nodes = [for (var i = 0; i < 9; i++) List<Object?>.filled(1000, null), List<Object?>.filled(989, null)];
  final collection = List<Object?>.filled(1000, null);
  final cycle = <Object?>[]; cycle.add(cycle);
  final alias = <Object?>[1];
  final owned = codec.capture([alias, alias]);
  alias.clear();
  final builder = codec.objectBuilder();
  builder.addScalar('a', 'é');
  builder.addList('b').addScalar(1);
  final finished = builder.finish();
  final metrics = codec.measure(finished);
  var sealed = false;
  try { builder.addScalar('c', 1); } catch (_) { sealed = true; }
  var child = '';
  try { codec.objectBuilder().addJson('a', List<Object?>.filled(1001, null), maxChildBytes: 1); }
  on PluginProtocolException catch (error) { child = error.code; }
  return {
    'bytes': codec.measure(bytes).serializedBytes,
    'nextByte': reject([...bytes.take(3), 'x' * 65524]),
    'nodes': codec.measure(nodes).nodes,
    'nextNode': reject([...nodes.take(9), List<Object?>.filled(990, null)]),
    'depth': codec.measure(nested(32)).maxContainerDepth,
    'nextDepth': reject(nested(33)),
    'collection': (codec.validateAndCopy(collection) as List).length,
    'nextCollection': reject(List<Object?>.filled(1001, null)),
    'stringBytes': codec.measure('é' * 32768).serializedBytes,
    'nextString': reject('é' * 32769),
    'utf8': [for (final value in ['ASCII', 'é', '😀', '\ud800', 'a\"\\\n']) SourceApiV1Validation.utf8Bytes(value)],
    'integer': codec.validateAndCopy(9007199254740991),
    'nextInteger': reject(9007199254740992),
    'cycle': reject(cycle), 'aliasNodes': owned.nodes,
    'ownedValue': ((owned.value as List)[0] as List)[0],
    'builderBytes': metrics.serializedBytes, 'builderNodes': metrics.nodes,
    'builderDepth': metrics.maxContainerDepth, 'sealed': sealed, 'nestedChild': child,
  };
}
''';
