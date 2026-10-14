import 'dart:convert';
import 'dart:io';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  test(
    'one-sided years constrain only their selected endpoint and never inherit defaults',
    () async {
      final runtime = await _openExample();
      for (final bound in [
        {'min': 2020.0},
        {'max': 2026.0},
      ]) {
        final response = await runtime.invoke('search', {
          'values': {
            'years': {'kind': 'range', ...bound},
          },
        });
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        final cursor = (response.result! as Map)['nextContinuation']! as Map;
        final parameters = Uri.parse(cursor['uri']! as String).queryParameters;
        expect(parameters.keys, [
          if (bound.containsKey('min')) 'year_from' else 'year_to',
        ]);
      }
      final fractional = await runtime.invoke('search', {
        'values': {
          'years': {'kind': 'range', 'min': 2020.5},
        },
      });
      expect(fractional.error?.code, 'source.invalid_request');
    },
  );
  test(
    'inspected example applies all six selections, exclusion, sort and resumed continuation',
    () async {
      final runtime = await _openExample();
      final schemaResponse = await runtime.invoke('getSearchSchema', null);
      expect(schemaResponse.isSuccess, isTrue, reason: schemaResponse.error?.code);
      final schema = SourceApiV1Codec.decodeSearchSchema(schemaResponse.result);
      expect(schema.sections.map((section) => section.id), ['content', 'publication', 'period']);
      expect(schema.sections.map((section) => section.kind), [
        SearchSectionKind.basic,
        SearchSectionKind.advanced,
        SearchSectionKind.advanced,
      ]);
      final tags = schema.sections.first.fields[2] as MultiChoiceField;
      expect(tags.defaultPositiveMode, PositiveMatchMode.any);
      expect((tags.options.first.canonical! as GenreOptionReference).value, TitleGenre.action);
      expect(tags.options[1].label!.resolve(LocaleTag.tryParse('en')!), 'Staff pick');
      final params = <String, Object?>{
        'query': 'minimal',
        'values': {
          'author': {'kind': 'text', 'value': 'Shinga'},
          'chapters': {'kind': 'number', 'value': 10},
          'completed': {'kind': 'boolean', 'value': false},
          'edition': {'kind': 'singleChoice', 'optionId': 'standard'},
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': ['action-local', 'staff'],
            'excluded': ['experimental'],
          },
          'years': {'kind': 'range', 'min': 2020, 'max': 2026},
        },
        'sort': {'id': 'chapters', 'direction': 'descending'},
      };
      SearchSchemaValidator.validateRequest(schema, SourceApiV1Codec.decodeSearchRequest(params));
      final first = await runtime.invoke('search', params);
      expect(first.isSuccess, isTrue, reason: first.error?.code);
      final page = first.result! as Map<String, Object?>;
      expect(_ids(page), ['second-title']);
      final cursor = page['nextContinuation']! as Map<String, Object?>;
      expect(cursor['offset'], 1);
      expect(Uri.parse(cursor['uri']! as String).queryParameters, {
        'q': 'minimal',
        'by': 'Shinga',
        'chapters_from': '10',
        'finished': '0',
        'edition': 'regular',
        'tags_any': '17,91',
        'tags_not': '113',
        'year_from': '2020',
        'year_to': '2026',
        'order': 'chapter_count',
        'direction': 'desc',
      });
      final resumed = await runtime.invoke('search', {...params, 'continuation': cursor});
      expect(resumed.isSuccess, isTrue, reason: resumed.error?.code);
      final last = resumed.result! as Map<String, Object?>;
      expect(_ids(last), ['minimal-title']);
      expect(last['nextContinuation'], isNull);
      final withoutExclusion = Map<String, Object?>.of(params);
      final values = Map<String, Object?>.of(params['values']! as Map<String, Object?>);
      values['tags'] = {
        'kind': 'multiChoice',
        'positiveMode': 'any',
        'included': ['action-local', 'staff'],
        'excluded': <Object>[],
      };
      withoutExclusion['values'] = values;
      final all = await runtime.collect(withoutExclusion);
      expect(all, ['second-title', 'experimental-title', 'minimal-title']);
      final changedFlow = await runtime.invoke('search', {
        ...params,
        'query': 'second',
        'continuation': cursor,
      });
      expect(changedFlow.error?.code, 'source.invalid_request');
      await runtime.waitForPhysicalExit();
      expect(runtime.scheduler.active, 0);
      expect(runtime.scheduler.queued, 0);
      expect(runtime.scheduler.quarantined, 0);
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test('query-only visits the catalog without local defaults, selection or sorting', () async {
    final runtime = await _openExample();
    final first = await runtime.invoke('search', {
      'query': 'minimal',
      'values': <String, Object?>{},
    });
    expect(first.isSuccess, isTrue, reason: first.error?.code);
    final firstPage = first.result! as Map<String, Object?>;
    expect(_ids(firstPage), ['minimal-title']);
    final cursor = firstPage['nextContinuation']! as Map<String, Object?>;
    expect(Uri.parse(cursor['uri']! as String).queryParameters, {'q': 'minimal'});
    final ids = await runtime.collect({'query': 'minimal', 'values': {}}, first: firstPage);
    expect(ids, [
      'minimal-title',
      'second-title',
      'experimental-title',
      'other-author',
      'short-title',
      'finished-title',
      'collector-title',
      'old-title',
      'untagged-title',
    ]);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test(
    'ANY positives include partial matches and empty sets retain untagged results',
    () async {
      final runtime = await _openExample();
      final params = <String, Object?>{
        'query': 'minimal',
        'values': {
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': ['action-local', 'experimental'],
            'excluded': <Object>[],
          },
        },
      };
      final response = await runtime.invoke('search', params);
      expect(response.isSuccess, isTrue, reason: response.error?.code);
      final page = response.result! as Map<String, Object?>;
      expect(_ids(page), ['minimal-title']);
      final cursor = page['nextContinuation']! as Map<String, Object?>;
      expect(Uri.parse(cursor['uri']! as String).queryParameters, {
        'q': 'minimal',
        'tags_any': '17,113',
      });
      expect(await runtime.collect(params, first: page), [
        'minimal-title',
        'second-title',
        'experimental-title',
        'other-author',
        'short-title',
        'finished-title',
        'collector-title',
        'old-title',
      ]);
      final empty = await runtime.invoke('search', {
        'query': 'minimal',
        'values': {
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': <Object>[],
            'excluded': <Object>[],
          },
        },
        'sort': {'id': 'chapters', 'direction': 'descending'},
      });
      expect(empty.isSuccess, isTrue, reason: empty.error?.code);
      final emptyPage = empty.result! as Map<String, Object?>;
      expect(_ids(emptyPage), ['untagged-title']);
      final emptyCursor = emptyPage['nextContinuation']! as Map<String, Object?>;
      expect(Uri.parse(emptyCursor['uri']! as String).queryParameters, {
        'q': 'minimal',
        'order': 'chapter_count',
        'direction': 'desc',
      });
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );

  test('ALL positives differ from ANY and exclusion takes precedence in both modes', () async {
    final runtime = await _openExample();
    Map<String, Object?> params(String field, List<String> excluded) => {
      'query': 'minimal',
      'values': {
        field: {
          'kind': 'multiChoice',
          'positiveMode': field == 'tagsAll' ? 'all' : 'any',
          'included': ['action-local', 'experimental'],
          'excluded': excluded,
        },
      },
    };
    expect(await runtime.collect(params('tagsAll', [])), ['experimental-title']);
    expect(await runtime.collect(params('tagsAll', ['staff'])), isEmpty);
    expect(await runtime.collect(params('tags', ['staff'])), isEmpty);
    expect(
      await runtime.collect({
        'values': {
          'tagsAll': {
            'kind': 'multiChoice',
            'positiveMode': 'all',
            'included': <String>[],
            'excluded': ['action-local'],
          },
        },
      }),
      ['untagged-title'],
    );
    await runtime.waitForPhysicalExit();
    expect(runtime.scheduler.active, 0);
    expect(runtime.scheduler.quarantined, 0);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test(
    'legal structural-looking range and multi IDs survive runtime admission and interpretation',
    () async {
      final original = await File(
        '../../examples/plugins/minimal_source/index.dart',
      ).readAsString();
      for (final id in ['directions', 'sort', 'cover', 'canonical']) {
        for (final kind in ['range', 'multiChoice']) {
          final originalId = kind == 'range' ? 'years' : 'tags';
          final runtime = await _openExample(
            source: original.replaceFirst("id: '$originalId'", "id: '$id'"),
          );
          final discovered = await runtime.invoke('getSearchSchema', null);
          expect(discovered.isSuccess, isTrue, reason: '$id/$kind: ${discovered.error?.code}');
          final schema = SourceApiV1Codec.decodeSearchSchema(discovered.result);
          final selected = kind == 'range'
              ? {'kind': 'range', 'min': 2020, 'max': 2026}
              : {
                  'kind': 'multiChoice',
                  'positiveMode': 'any',
                  'included': ['experimental'],
                  'excluded': ['staff'],
                };
          final params = <String, Object?>{
            'values': {id: selected},
            'sort': {'id': 'chapters', 'direction': 'descending'},
          };
          SearchSchemaValidator.validateRequest(
            schema,
            SourceApiV1Codec.decodeSearchRequest(params),
          );
          expect(
            await runtime.collect(params),
            kind == 'range'
                ? [
                    'untagged-title',
                    'second-title',
                    'collector-title',
                    'finished-title',
                    'experimental-title',
                    'other-author',
                    'minimal-title',
                    'short-title',
                  ]
                : <Object?>[],
          );
          // Nonempty positive match checks the same colliding multichoice ID too.
          if (kind == 'multiChoice') {
            params['values'] = {
              id: {
                'kind': 'multiChoice',
                'positiveMode': 'any',
                'included': ['experimental'],
                'excluded': <String>[],
              },
            };
            expect(await runtime.collect(params), ['experimental-title']);
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );

  test('overlapping local and query-only workers cannot share selections or defaults', () async {
    final runtime = await _openExample();
    final responses = await Future.wait([
      runtime.invoke('search', {
        'values': {
          'completed': {'kind': 'boolean', 'value': true},
        },
      }),
      runtime.invoke('search', {'query': 'minimal', 'values': <String, Object?>{}}),
    ]);
    for (final response in responses) {
      expect(response.isSuccess, isTrue, reason: response.error?.code);
    }
    expect(_ids(responses[0].result! as Map<String, Object?>), ['finished-title']);
    final queryPage = responses[1].result! as Map<String, Object?>;
    expect(_ids(queryPage), ['minimal-title']);
    expect(
      Uri.parse(
        (queryPage['nextContinuation']! as Map<String, Object?>)['uri']! as String,
      ).queryParameters,
      {'q': 'minimal'},
    );
    await runtime.waitForPhysicalExit();
    expect(runtime.scheduler.active, 0);
    expect(runtime.scheduler.queued, 0);
    expect(runtime.scheduler.quarantined, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('invalid author defaults remain plugin failures rather than selection failures', () async {
    final source = await File('../../examples/plugins/minimal_source/index.dart').readAsString();
    final runtime = await _openExample(
      source: source.replaceFirst('defaultValue: NumberValue(0)', 'defaultValue: NumberValue(-1)'),
    );
    final response = await runtime.invoke('getSearchSchema', null);
    expect(response.error?.code, 'plugin.exception');
    expect(response.error?.category, PluginErrorCategory.pluginException);
    await runtime.waitForPhysicalExit();
    expect(runtime.scheduler.active, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'interpreted example rejects unsupported active selections instead of ignoring them',
    () async {
      final runtime = await _openExample();
      for (final params in <Map<String, Object?>>[
        {
          'values': {
            'missing': {'kind': 'boolean', 'value': false},
          },
        },
        {
          'values': {
            'edition': {'kind': 'singleChoice', 'optionId': 'missing'},
          },
        },
        {
          'values': {
            'chapters': {'kind': 'text', 'value': '10'},
          },
        },
        {
          'values': {
            'chapters': {'kind': 'number', 'value': -1},
          },
        },
        {
          'values': {},
          'sort': {'id': 'name', 'direction': 'descending'},
        },
      ]) {
        final response = await runtime.invoke('search', params);
        expect(response.error?.code, 'source.invalid_request');
        expect(response.error?.category, PluginErrorCategory.pluginException);
      }
      final intersection = await runtime.invoke('search', {
        'values': {
          'tags': {
            'kind': 'multiChoice',
            'positiveMode': 'any',
            'included': ['staff'],
            'excluded': ['staff'],
          },
        },
      });
      expect(intersection.error?.code, 'api.params_invalid');
      expect(intersection.error?.category, PluginErrorCategory.protocolViolation);
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

List<Object?> _ids(Map<String, Object?> page) => [
  for (final item in page['items']! as List<Object?>) (item! as Map<String, Object?>)['id'],
];

Future<_ExampleRuntime> _openExample({String? source}) async {
  final api = PluginApiRegistry(
    adapters: const [D4rtPluginApiV1Profile()],
  );
  final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
  final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
  final inspection =
      await PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        catalog: catalog,
      ).inspect(
        source == null
            ? DirectoryPluginPackageReader(Directory('../../examples/plugins/minimal_source'))
            : MemoryPluginPackageReader(
                files: {
                  pluginManifestPath: await File(
                    '../../examples/plugins/minimal_source/manifest.json',
                  ).readAsBytes(),
                  'index.dart': utf8.encode(source),
                },
              ),
      );
  expect(
    inspection,
    isA<ValidPluginPackage>(),
    reason: inspection.diagnostics.map((item) => '${item.code}: ${item.message}').join('\n'),
  );
  final scheduler = PluginInvocationScheduler();
  return _ExampleRuntime(
    (inspection as ValidPluginPackage).artifact,
    scheduler,
    PluginRuntimeExecutor(
      catalog: catalog,
      scheduler: scheduler,
      currentLocale: () => LocaleTag.tryParse('en')!,
    ),
  );
}

final class _ExampleRuntime {
  _ExampleRuntime(this.artifact, this.scheduler, this.executor);
  final PluginExecutableArtifact artifact;
  final PluginInvocationScheduler scheduler;
  final PluginRuntimeExecutor executor;
  int invocation = 0;
  Future<void> waitForPhysicalExit() async {
    final cancellation = PluginCancellationController();
    final held = <PluginSchedulerLease>[];
    try {
      // Hold all slots together, with bounded cleanup even on failed admission.
      for (var index = 0; index < scheduler.maxConcurrent; index++) {
        final decision = await scheduler
            .schedule('physical-exit-proof', cancellationToken: cancellation.token)
            .timeout(const Duration(seconds: 5));
        expect(decision.lease, isNotNull);
        held.add(decision.lease!);
      }
    } finally {
      cancellation.cancel();
      for (final lease in held) {
        lease.releaseConfirmed();
      }
    }
  }

  Future<PluginInvocationResponse> invoke(String method, Object? params) => executor.invoke(
    artifact: artifact,
    invocationId: 'search-proof-${++invocation}',
    method: method,
    params: params,
    limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
  );
  Future<List<Object?>> collect(Map<String, Object?> params, {Map<String, Object?>? first}) async {
    final result = <Object?>[];
    var nextParams = params;
    var page = first;
    for (var i = 0; i < 10; i++) {
      if (page == null) {
        final response = await invoke('search', nextParams);
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        page = response.result! as Map<String, Object?>;
      }
      result.addAll(_ids(page));
      final continuation = page['nextContinuation'];
      if (continuation == null) return result;
      nextParams = {...nextParams, 'continuation': continuation};
      page = null;
    }
    fail('Catalog flow did not terminate.');
  }
}
