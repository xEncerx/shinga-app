import 'dart:convert';
import 'dart:io';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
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
        final response = await runtime.invoke(
          'search',
          SourceSearchRequest(
            values: {
              'years': RangeValue(min: bound['min'], max: bound['max']),
            },
          ),
        );
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        final cursor = (response.result! as SourceSearchResult).nextContinuation! as Map;
        final parameters = Uri.parse(cursor['uri']! as String).queryParameters;
        expect(parameters.keys, [
          if (bound.containsKey('min')) 'year_from' else 'year_to',
        ]);
      }
      final fractional = await runtime.invoke(
        'search',
        SourceSearchRequest(
          values: {
            'years': RangeValue(min: 2020.5),
          },
        ),
      );
      expect(fractional.error?.code, 'source.invalid_request');
    },
  );
  test(
    'inspected example applies all six selections, exclusion, sort and resumed continuation',
    () async {
      final runtime = await _openExample();
      final schemaResponse = await runtime.invoke('getSearchSchema', null);
      expect(schemaResponse.isSuccess, isTrue, reason: schemaResponse.error?.code);
      final schema = schemaResponse.result! as SourceSearchSchema;
      expect(schema.sections.map((section) => section.id), ['content', 'publication', 'period']);
      expect(schema.sections.map((section) => section.kind), [
        SearchSectionKind.basic,
        SearchSectionKind.advanced,
        SearchSectionKind.advanced,
      ]);
      final tags = schema.sections.first.fields[2] as MultiChoiceField;
      expect(tags.defaultPositiveMode, PositiveMatchMode.any);
      expect(tags.options.first.label.resolve(LocaleTag.tryParse('en')!), 'Action');
      expect(tags.options[1].label.resolve(LocaleTag.tryParse('en')!), 'Staff pick');
      final values = <String, SearchValue>{
        'author': const TextValue('Example Author'),
        'chapters': NumberValue(10),
        'completed': const BooleanValue(false),
        'edition': SingleChoiceValue('standard'),
        'tags': MultiChoiceValue(
          positiveMode: PositiveMatchMode.any,
          included: ['action-local', 'staff'],
          excluded: ['experimental'],
        ),
        'years': RangeValue(min: 2020, max: 2026),
      };
      final sort = SourceSortSelection(id: 'chapters', direction: SourceSortDirection.descending);
      SourceSearchRequest request({String query = 'minimal', Object? continuation}) =>
          SourceSearchRequest(query: query, values: values, sort: sort, continuation: continuation);
      SearchSchemaValidator.validateRequest(schema, request());
      final first = await runtime.invoke('search', request());
      expect(first.isSuccess, isTrue, reason: first.error?.code);
      final page = first.result! as SourceSearchResult;
      expect(_ids(page), ['second-title']);
      final cursor = page.nextContinuation! as Map<String, Object?>;
      expect(cursor['offset'], 1);
      expect(Uri.parse(cursor['uri']! as String).queryParameters, {
        'q': 'minimal',
        'by': 'Example Author',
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
      final resumed = await runtime.invoke('search', request(continuation: cursor));
      expect(resumed.isSuccess, isTrue, reason: resumed.error?.code);
      final last = resumed.result! as SourceSearchResult;
      expect(_ids(last), ['minimal-title']);
      expect(last.nextContinuation, isNull);
      values['tags'] = MultiChoiceValue(
        positiveMode: PositiveMatchMode.any,
        included: ['action-local', 'staff'],
      );
      final all = await runtime.collect(request());
      expect(all, ['second-title', 'experimental-title', 'minimal-title']);
      final changedFlow = await runtime.invoke(
        'search',
        request(query: 'second', continuation: cursor),
      );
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
    final first = await runtime.invoke('search', SourceSearchRequest(query: 'minimal'));
    expect(first.isSuccess, isTrue, reason: first.error?.code);
    final firstPage = first.result! as SourceSearchResult;
    expect(_ids(firstPage), ['minimal-title']);
    final cursor = firstPage.nextContinuation! as Map<String, Object?>;
    expect(Uri.parse(cursor['uri']! as String).queryParameters, {'q': 'minimal'});
    final ids = await runtime.collect(SourceSearchRequest(query: 'minimal'), first: firstPage);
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
      final params = SourceSearchRequest(
        query: 'minimal',
        values: {
          'tags': MultiChoiceValue(
            positiveMode: PositiveMatchMode.any,
            included: ['action-local', 'experimental'],
          ),
        },
      );
      final response = await runtime.invoke('search', params);
      expect(response.isSuccess, isTrue, reason: response.error?.code);
      final page = response.result! as SourceSearchResult;
      expect(_ids(page), ['minimal-title']);
      final cursor = page.nextContinuation! as Map<String, Object?>;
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
      final empty = await runtime.invoke(
        'search',
        SourceSearchRequest(
          query: 'minimal',
          values: {'tags': MultiChoiceValue(positiveMode: PositiveMatchMode.any)},
          sort: SourceSortSelection(id: 'chapters', direction: SourceSortDirection.descending),
        ),
      );
      expect(empty.isSuccess, isTrue, reason: empty.error?.code);
      final emptyPage = empty.result! as SourceSearchResult;
      expect(_ids(emptyPage), ['untagged-title']);
      final emptyCursor = emptyPage.nextContinuation! as Map<String, Object?>;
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
    SourceSearchRequest params(String field, List<String> excluded) => SourceSearchRequest(
      query: 'minimal',
      values: {
        field: MultiChoiceValue(
          positiveMode: field == 'tagsAll' ? PositiveMatchMode.all : PositiveMatchMode.any,
          included: ['action-local', 'experimental'],
          excluded: excluded,
        ),
      },
    );
    expect(await runtime.collect(params('tagsAll', [])), ['experimental-title']);
    expect(await runtime.collect(params('tagsAll', ['staff'])), isEmpty);
    expect(await runtime.collect(params('tags', ['staff'])), isEmpty);
    expect(
      await runtime.collect(
        SourceSearchRequest(
          values: {
            'tagsAll': MultiChoiceValue(
              positiveMode: PositiveMatchMode.all,
              excluded: ['action-local'],
            ),
          },
        ),
      ),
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
        'integration_test/fixtures/minimal_source/index.dart',
      ).readAsString();
      for (final id in ['directions', 'sort', 'cover', 'canonical']) {
        for (final kind in ['range', 'multiChoice']) {
          final originalId = kind == 'range' ? 'years' : 'tags';
          final runtime = await _openExample(
            source: original.replaceFirst("id: '$originalId'", "id: '$id'"),
          );
          final discovered = await runtime.invoke('getSearchSchema', null);
          expect(discovered.isSuccess, isTrue, reason: '$id/$kind: ${discovered.error?.code}');
          final schema = discovered.result! as SourceSearchSchema;
          final selected = kind == 'range'
              ? RangeValue(min: 2020, max: 2026)
              : MultiChoiceValue(
                  positiveMode: PositiveMatchMode.any,
                  included: ['experimental'],
                  excluded: ['staff'],
                );
          final sort = SourceSortSelection(
            id: 'chapters',
            direction: SourceSortDirection.descending,
          );
          final params = SourceSearchRequest(values: {id: selected}, sort: sort);
          SearchSchemaValidator.validateRequest(schema, params);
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
            final positive = SourceSearchRequest(
              values: {
                id: MultiChoiceValue(
                  positiveMode: PositiveMatchMode.any,
                  included: ['experimental'],
                ),
              },
              sort: sort,
            );
            expect(await runtime.collect(positive), ['experimental-title']);
          }
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );

  test('overlapping local and query-only workers cannot share selections or defaults', () async {
    final runtime = await _openExample();
    final responses = await Future.wait([
      runtime.invoke(
        'search',
        SourceSearchRequest(values: {'completed': const BooleanValue(true)}),
      ),
      runtime.invoke('search', SourceSearchRequest(query: 'minimal')),
    ]);
    for (final response in responses) {
      expect(response.isSuccess, isTrue, reason: response.error?.code);
    }
    expect(_ids(responses[0].result! as SourceSearchResult), ['finished-title']);
    final queryPage = responses[1].result! as SourceSearchResult;
    expect(_ids(queryPage), ['minimal-title']);
    expect(
      Uri.parse(
        (queryPage.nextContinuation! as Map<String, Object?>)['uri']! as String,
      ).queryParameters,
      {'q': 'minimal'},
    );
    await runtime.waitForPhysicalExit();
    expect(runtime.scheduler.active, 0);
    expect(runtime.scheduler.queued, 0);
    expect(runtime.scheduler.quarantined, 0);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('invalid author defaults remain plugin failures rather than selection failures', () async {
    final source = await File(
      'integration_test/fixtures/minimal_source/index.dart',
    ).readAsString();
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
      for (final params in <SourceSearchRequest>[
        SourceSearchRequest(values: {'missing': const BooleanValue(false)}),
        SourceSearchRequest(values: {'edition': SingleChoiceValue('missing')}),
        SourceSearchRequest(values: {'chapters': const TextValue('10')}),
        SourceSearchRequest(values: {'chapters': NumberValue(-1)}),
        SourceSearchRequest(
          sort: SourceSortSelection(id: 'name', direction: SourceSortDirection.descending),
        ),
      ]) {
        final response = await runtime.invoke('search', params);
        expect(response.error?.code, 'source.invalid_request');
        expect(response.error?.category, PluginErrorCategory.pluginException);
      }
      expect(
        () => MultiChoiceValue(
          positiveMode: PositiveMatchMode.any,
          included: ['staff'],
          excluded: ['staff'],
        ),
        throwsArgumentError,
      );
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

List<String> _ids(SourceSearchResult page) => [
  for (final item in page.items) item.id.value,
];

Future<_ExampleRuntime> _openExample({String? source}) async {
  const api = D4rtPluginApiV1Profile();
  final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
  final catalog = PluginProfileCatalog(apiAdapter: api, runtimeAdapters: adapters);
  final inspection =
      await PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        catalog: catalog,
      ).inspect(
        source == null
            ? DirectoryPluginPackageReader(
                Directory('integration_test/fixtures/minimal_source'),
              )
            : MemoryPluginPackageReader(
                files: {
                  pluginManifestPath: await File(
                    'integration_test/fixtures/minimal_source/manifest.json',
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
  Future<List<String>> collect(SourceSearchRequest params, {SourceSearchResult? first}) async {
    final result = <String>[];
    var nextParams = params;
    var page = first;
    for (var i = 0; i < 10; i++) {
      if (page == null) {
        final response = await invoke('search', nextParams);
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        page = response.result! as SourceSearchResult;
      }
      result.addAll(_ids(page));
      final continuation = page.nextContinuation;
      if (continuation == null) return result;
      nextParams = SourceSearchRequest(
        query: params.query,
        values: params.values,
        sort: params.sort,
        continuation: continuation,
      );
      page = null;
    }
    fail('Catalog flow did not terminate.');
  }
}
