import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('SDK bridge bounds raw collections before coercion and preserves type errors', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    var bounded = false;
    var badType = false;
    try { SourceHttpBody.form(List.filled(1001, 'not a field') as dynamic); }
    on SourceHttpException catch (error) { bounded = error.code == 'http.invalid_request'; }
    try { SourceHttpBody.form(['not a field'] as dynamic); }
    on ArgumentError { badType = true; }
    final valid = SourceHttpBody.form([SourceHttpField('key', 'value')]);
    return SourceSearchResult(items: [], nextContinuation: {
      'bounded': bounded, 'badType': badType, 'valid': valid is SourceHttpFormBody,
    });
  }
}
''';
    final response = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, {
      'bounded': true,
      'badType': true,
      'valid': true,
    });
  });

  test('complete eighteen-field title details reach the executor consumer through D4rt', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => SourceTitleDetails(
    id: id, title: _text('Title'), cover: SourceCover(originalUrl: Uri.parse('https://example.com/cover')),
    status: _text('Ongoing'), type: _text('Manga'),
    altNames: ['Alternate', '星の別名', 'Другое имя'],
    chapters: 1, views: 2, volumes: 3, favorites: 4, rating: 5.5, scoredBy: 6,
    releasedAt: DateTime.utc(2020), endedAt: DateTime.utc(2021),
    genres: [_text('Action')], categories: [_text('Full color')],
    authors: ['Author'], description: _text('Description'),
  );
}
LocalizedText _text(String value) => LocalizedText({LocaleTag.tryParse('en')!: value});
''';
    final response = await _invoke(
      source,
      method: 'getTitle',
      params: SourceTitleId('full-details'),
    );
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    final details = response.result! as SourceTitleDetails;
    expect(details.id.value, 'full-details');
    expect(details.description!.resolve(LocaleTag.tryParse('en')!), 'Description');
    expect(details.altNames, ['Alternate', '星の別名', 'Другое имя']);
    expect(details.endedAt, DateTime.utc(2021));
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
          params: SourceSearchRequest(
            values: {
              'years': RangeValue(min: bounds['min'], max: bounds['max']),
              'rating': RangeValue(min: 1.5),
              'chapters': NumberValue(0.0),
            },
          ),
        );
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        expect((response.result! as SourceSearchResult).nextContinuation, {
          ...bounds,
          'rating': 1.5,
        });
      }
      for (final value in [
        <String, SearchValue>{'years': RangeValue(min: 0.5)},
        <String, SearchValue>{'chapters': NumberValue(0.5)},
      ]) {
        final response = await _invoke(
          source,
          method: 'search',
          params: SourceSearchRequest(values: value),
        );
        expect(response.error?.code, 'source.invalid_request');
      }
      final empty = await _invoke(
        source,
        method: 'search',
        params: SourceSearchRequest(),
      );
      expect(empty.isSuccess, isTrue, reason: empty.error?.code);
      expect((empty.result! as SourceSearchResult).nextContinuation, isEmpty);
    },
  );
  test('author code cannot acquire the removed internal codec hook', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    try { __shingaBoundedJson('builder', [262144, 262144, 32]); }
    catch (_) { return SourceSearchResult(items: [], nextContinuation: {'blocked': true}); }
    throw StateError('Unexpected internal codec authority');
  }
}
''';
    final result = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(result.isSuccess, isTrue, reason: result.error?.code);
    expect((result.result! as SourceSearchResult).nextContinuation, {'blocked': true});
  });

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
      final details = await _invoke(source, method: 'getTitle', params: SourceTitleId(exact));
      expect(details.isSuccess, isTrue, reason: details.error?.code);
      expect((details.result! as SourceTitleDetails).id.value, exact);
      final search = await _invoke(
        source,
        method: 'search',
        params: SourceSearchRequest(),
      );
      expect(search.isSuccess, isTrue, reason: search.error?.code);
      final items = (search.result! as SourceSearchResult).items;
      expect(items.single.id.value, exact);
      expect(() => SourceTitleId('${exact}a'), throwsArgumentError);
      final constructor = await _invoke(
        source,
        method: 'search',
        params: SourceSearchRequest(query: '${exact}a'),
      );
      expect(constructor.error?.code, 'plugin.exception');
      final special = '< > % / ? # 😀 ${'x' * 158}';
      final reader = await _invoke(
        source,
        method: 'getInitialReadUrl',
        params: SourceTitleId(special),
      );
      expect(reader.isSuccess, isTrue, reason: reader.error?.code);
      expect(
        reader.result,
        Uri.parse('https://example.com/read/${Uri.encodeComponent(special)}/main'),
      );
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
    final fields = (schema.result! as SourceSearchSchema).sections.single.fields;
    expect((fields.first as NumberField).min, 0);
    expect((fields.first as NumberField).max, 9999);
    final result = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(result.isSuccess, isTrue, reason: result.error?.code);
    expect((result.result! as SourceSearchResult).nextContinuation, {'min': 0, 'max': 2});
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
    final result = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(result.isSuccess, isTrue, reason: result.error?.code);
    expect((result.result! as SourceSearchResult).nextContinuation, {
      'supported': true,
      'code': 'http.denied',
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

  test('executes untouched author source with native SDK bridges', () async {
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
    final schema = response.result! as SourceSearchSchema;
    expect(schema.sections, isEmpty);
    expect(schema.sorts, isEmpty);
    final search = await _invoke(
      source,
      method: 'search',
      params: SourceSearchRequest(),
    );
    expect(search.isSuccess, isTrue, reason: search.error?.code);
    final items = (search.result! as SourceSearchResult).items;
    expect(items.single.id.value, 'title-1');
    expect(items.single.title.resolve(LocaleTag.tryParse('en')!), 'Title');
    expect(items.single.cover, isNull);
    expect(items.single.status!.resolve(LocaleTag.tryParse('en')!), 'Ongoing');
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
        altNames: [], genres: [], categories: [], authors: []);
  Future<SourceHome> getHome() async => SourceHome([]);
}
''';
    final schema = await _invoke(source, method: 'getSearchSchema');
    expect(schema.isSuccess, isTrue, reason: schema.error?.code);
    expect((schema.result! as SourceSearchSchema).sections, isEmpty);
    expect((schema.result! as SourceSearchSchema).sorts, isEmpty);
    final page = await _invoke(
      source,
      method: 'search',
      params: SourceSearchRequest(
        values: {
          'tags': MultiChoiceValue(positiveMode: PositiveMatchMode.any),
        },
      ),
    );
    expect(page.isSuccess, isTrue, reason: page.error?.code);
    expect((page.result! as SourceSearchResult).nextContinuation, {
      'included': <Object?>[],
      'excluded': <Object?>[],
    });
    final title = await _invoke(source, method: 'getTitle', params: SourceTitleId('id'));
    expect(title.isSuccess, isTrue, reason: title.error?.code);
    expect((title.result! as SourceTitleDetails).altNames, isEmpty);
    final home = await _invoke(source, method: 'getHome');
    expect(home.isSuccess, isTrue, reason: home.error?.code);
    expect((home.result! as SourceHome).sections, isEmpty);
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
        params: SourceSearchRequest(),
      );

      expect(response.isSuccess, isTrue, reason: response.error?.code);
      expect((response.result! as SourceSearchResult).nextContinuation, {
        'supported': true,
        'platform': isA<String>(),
        'locale': 'en',
        'setting': 'settings.unknown_id',
        'storage': 'capability.denied',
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
        params: SourceTitleId('title-id'),
      );
      expect(response.error?.category, PluginErrorCategory.pluginException);
      expect(response.error?.code, entry.value.code);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('SDK model validation remains catchable as ArgumentError', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    try {
      SourceTitleId(' ');
    } on ArgumentError {
      return SourceSearchResult(items: [], nextContinuation: 'caught');
    }
    return SourceSearchResult(items: [], nextContinuation: 'not caught');
  }
}
''';
    final response = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, 'caught');
  });

  test('localized model validation is an author failure and remains catchable', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    if (request.query == 'uncaught') {
      LocalizedText({});
    }
    try {
      LocalizedText({});
    } on ArgumentError {
      return SourceSearchResult(items: [], nextContinuation: 'caught');
    }
    return SourceSearchResult(items: [], nextContinuation: 'not caught');
  }
}
''';
    final caught = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(caught.isSuccess, isTrue, reason: caught.error?.code);
    expect((caught.result! as SourceSearchResult).nextContinuation, 'caught');
    final uncaught = await _invoke(
      source,
      method: 'search',
      params: SourceSearchRequest(query: 'uncaught'),
    );
    expect(uncaught.error?.category, PluginErrorCategory.pluginException);
    expect(uncaught.error?.code, 'plugin.exception');
  });

  test('bridge argument conversion failure is not an SDK validation failure', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final dynamic invalid = 42;
    SourceTitleId(invalid);
    return SourceSearchResult(items: []);
  }
}
''';
    final response = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(response.error?.category, PluginErrorCategory.engineFailure);
    expect(response.error?.code, 'engine.failure');
  });

  test('optional default and generic author exception remain safe plugin outcomes', () async {
    final unsupported = await _invoke(_baseSource, method: 'getHome');
    final unsupportedReader = await _invoke(
      _baseSource,
      method: 'getInitialReadUrl',
      params: SourceTitleId('title-id'),
    );
    final generic = await _invoke(
      _throwingSource('StateError'),
      method: 'getTitle',
      params: SourceTitleId('title-id'),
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
    final response = await _invoke(
      source,
      method: 'getInitialReadUrl',
      params: SourceTitleId('title-id'),
    );
    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.result_invalid');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'all five interpreted routes preserve externally specified enums and method results',
    () async {
      final schemaResponse = await _invoke(_enumSource, method: 'getSearchSchema');
      expect(schemaResponse.isSuccess, isTrue, reason: schemaResponse.error?.code);
      final schema = schemaResponse.result! as SourceSearchSchema;
      expect(schema.sections.map((section) => section.id), ['basic', 'advanced']);
      expect(schema.sections.map((section) => section.kind), [
        SearchSectionKind.basic,
        SearchSectionKind.advanced,
      ]);
      final any = schema.sections.first.fields.single as MultiChoiceField;
      final all = schema.sections.last.fields.single as MultiChoiceField;
      expect([any.id, all.id], ['any-tags', 'all-tags']);
      expect(
        [any.defaultPositiveMode, all.defaultPositiveMode],
        [
          PositiveMatchMode.any,
          PositiveMatchMode.all,
        ],
      );
      expect(any.positiveModes, [PositiveMatchMode.any]);
      expect(all.positiveModes, [PositiveMatchMode.all]);
      expect([any.allowExclusion, all.allowExclusion], [false, true]);
      expect([any.options.single.id, all.options.single.id], ['a', 'b']);
      expect(schema.sorts.single.directions, [
        SourceSortDirection.ascending,
        SourceSortDirection.descending,
      ]);
      for (final direction in SourceSortDirection.values) {
        final response = await _invoke(
          _enumSource,
          method: 'search',
          params: SourceSearchRequest(
            sort: SourceSortSelection(id: 'order', direction: direction),
          ),
        );
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        final page = response.result! as SourceSearchResult;
        expect(page.items, isEmpty);
        expect(page.nextContinuation, direction == SourceSortDirection.ascending ? 'asc' : 'desc');
      }
      final titleResponse = await _invoke(
        _enumSource,
        method: 'getTitle',
        params: SourceTitleId('fixture-title'),
      );
      expect(titleResponse.isSuccess, isTrue, reason: titleResponse.error?.code);
      final title = titleResponse.result! as SourceTitleDetails;
      final en = LocaleTag.tryParse('en')!;
      expect(title.id.value, 'fixture-title');
      expect(title.title.resolve(en), 'Title');
      expect(title.cover, isNull);
      expect(title.status!.resolve(en), 'Ongoing');
      expect(title.type!.resolve(en), 'Manga');
      expect([
        title.altNames,
        title.genres,
        title.categories,
        title.authors,
      ], everyElement(isEmpty));
      final homeResponse = await _invoke(_enumSource, method: 'getHome');
      expect(homeResponse.isSuccess, isTrue, reason: homeResponse.error?.code);
      final sections = (homeResponse.result! as SourceHome).sections;
      expect(sections.map((section) => section.id), [
        'recommended',
        'latest',
        'popular',
        'trending',
        'custom',
      ]);
      expect(sections.map((section) => section.kind), SourceHomeSectionKind.values);
      expect(sections.map((section) => section.layout), [
        SourceHomeSectionLayout.carousel,
        SourceHomeSectionLayout.grid,
        SourceHomeSectionLayout.carousel,
        SourceHomeSectionLayout.grid,
        SourceHomeSectionLayout.carousel,
      ]);
      expect(sections.map((section) => section.title.resolve(en)), everyElement('Home'));
      expect(sections.map((section) => section.items), everyElement(isEmpty));
      final reader = await _invoke(
        _enumSource,
        method: 'getInitialReadUrl',
        params: SourceTitleId('fixture-title'),
      );
      expect(reader.isSuccess, isTrue, reason: reader.error?.code);
      expect(reader.result, Uri.parse('https://example.com/read/fixture-title'));
      for (final spelling in ['Ascending', 'asc', 'SourceSortDirection.descending', 'future']) {
        expect(SourceSortDirection.fromId(spelling), isNull);
        final response = await _invoke(_enumSource, method: 'search', params: spelling);
        expect(response.error?.category, PluginErrorCategory.protocolViolation);
        expect(response.error?.code, 'api.params_invalid');
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test('URI-scoped native HTML parsing exposes DOM relationships and selectors', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:html/parser.dart' as html;
import 'package:html/dom.dart' as dom;
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final document = html.parse('<main><a href="/one">One</a><a>Two</a></main>');
    final main = document.querySelector('main')!;
    final links = main.querySelectorAll('a');
    final fragment = html.parseFragment('<span>Fragment</span>');
    return SourceSearchResult(items: [], nextContinuation: {
      'count': links.length,
      'text': links.first.text,
      'href': links.first.attributes['href'],
      'missing': document.querySelector('.missing') == null,
      'parent': links.first.parent == main,
      'sibling': links.first.nextElementSibling == links.last,
      'isNode': links.first is dom.Node,
      'fragment': fragment.querySelector('span')!.outerHtml,
    });
  }
}
''';
    final response = await _invoke(source, method: 'search', params: SourceSearchRequest());
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, {
      'count': 2,
      'text': 'One',
      'href': '/one',
      'missing': true,
      'parent': true,
      'sibling': true,
      'isNode': true,
      'fragment': '<span>Fragment</span>',
    });
  }, timeout: const Timeout(Duration(minutes: 2)));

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

  test('rejects oversized continuation during native request construction', () {
    final continuation = _OversizedContinuation();
    expect(() => SourceSearchRequest(continuation: continuation), throwsArgumentError);
    expect(continuation.reads, lessThan(continuation.length));
  });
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
    final values = <String, SearchValue>{'mode': const TextValue('before')};
    final params = SourceSearchRequest(values: values);
    final pending = _invoke(source, method: 'search', params: params, scheduler: scheduler);
    while (scheduler.queued == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    values['mode'] = const TextValue('after');
    lease.releaseConfirmed();

    final response = await pending;
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, 'before');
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
    final params = SourceSearchRequest(
      values: UnmodifiableMapView<String, SearchValue>({
        'options': MultiChoiceValue(
          positiveMode: PositiveMatchMode.any,
          included: UnmodifiableListView<String>(['view']),
          excluded: UnmodifiableListView<String>(['hidden']),
        ),
      }),
      sort: SourceSortSelection(id: 'local-order', direction: SourceSortDirection.ascending),
      continuation: UnmodifiableMapView<String, Object?>({
        'pages': List<Object?>.unmodifiable(['next']),
      }),
    );

    final response = await _invoke(source, method: 'search', params: params);
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, {
      'mode': 'view',
      'excluded': 'hidden',
      'page': 'next',
      'sort': 'local-order',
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
      params: SourceSearchRequest(),
    );
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, 'from-factory');
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('native payload depth31 crosses the D4rt hop and32 rejects before launch', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async =>
      SourceSearchResult(items: [], nextContinuation: request.continuation);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    // The model is depth zero; 30 arrays and the scalar occupy depths1..31.
    final exact = jsonDecode('${'[' * 30}true${']' * 30}');
    final response = await _invoke(
      source,
      method: 'search',
      params: SourceSearchRequest(continuation: exact),
    );
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect((response.result! as SourceSearchResult).nextContinuation, exact);
    final scheduler = PluginInvocationScheduler();
    var spawned = false;
    final rejected = await _invoke(
      source,
      method: 'search',
      scheduler: scheduler,
      params: SourceSearchRequest(continuation: jsonDecode('${'[' * 31}true${']' * 31}')),
      workerSpawner: (_, launch) {
        spawned = true;
        launch();
      },
    );
    expect(rejected.error?.category, PluginErrorCategory.protocolViolation);
    expect(rejected.error?.code, 'invocation.request_invalid');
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
  const api = D4rtPluginApiV1Profile();
  final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter(policy: policy)]);
  final catalog = PluginProfileCatalog(apiAdapter: api, runtimeAdapters: adapters);
  final inspector = PluginPackageInspector(
    manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
    catalog: catalog,
  );
  final package = MemoryPluginPackageReader(
    files: {
      pluginManifestPath: utf8.encode(
        jsonEncode({
          'manifestVersion': 1,
          'id': 'dev.example.d4rt-fixture',
          'name': 'D4rt Fixture',
          'version': '1.0.0',
          'pluginApiVersion': '>=1.0.0 <2.0.0',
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
