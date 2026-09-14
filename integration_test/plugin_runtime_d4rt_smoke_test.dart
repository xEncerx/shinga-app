import 'dart:io';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:test/test.dart';

void main() {
  test('minimal source completes the full production Plugin API-v1 flow', () async {
    final wire = PluginWireProtocolRegistry.builtIn();
    final api = PluginApiRegistry.builtIn(wire);
    final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
    final inspector = PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      apiRegistry: api,
      adapterRegistry: adapters,
    );
    final inspected = await inspector.inspect(
      DirectoryPluginPackageReader(Directory('examples/plugins/minimal_source')),
    );
    expect(
      inspected,
      isA<ValidPluginPackage>(),
      reason: inspected.diagnostics.map((item) => '${item.code}: ${item.message}').join('\n'),
    );
    final artifact = (inspected as ValidPluginPackage).artifact;
    final scheduler = PluginInvocationScheduler();
    final executor = PluginRuntimeExecutor(
      apiRegistry: api,
      adapters: adapters,
      scheduler: scheduler,
    );
    final cases = <String, Object?>{
      'getSearchSchema': null,
      'search': {
        'query': 'minimal',
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
        'customFilters': <String, Object?>{},
      },
      'getTitle': 'minimal-title',
      'getHome': null,
      'getInitialReadUrl': 'minimal-title',
    };

    final responses = <String, PluginInvocationResponse>{};
    for (final entry in cases.entries) {
      responses[entry.key] = await executor.invoke(
        PluginInvocation(
          artifact: artifact,
          request: PluginInvocationRequestV1(
            invocationId: 'smoke-${entry.key}',
            pluginId: artifact.pluginId,
            pluginVersion: artifact.pluginVersion,
            pluginApiVersion: artifact.pluginApiVersion,
            method: entry.key,
            params: entry.value,
          ),
          limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
        ),
      );
    }

    for (final entry in responses.entries) {
      expect(
        entry.value.isSuccess,
        isTrue,
        reason: '${entry.key}: ${entry.value.error?.category.name}/${entry.value.error?.code}',
      );
    }
    expect((responses['search']!.result! as Map<String, Object?>)['items'], isNotEmpty);
    expect(responses['getInitialReadUrl']!.result, 'https://example.com/read/minimal-title');
    expect(scheduler.active, 0);
    expect(scheduler.queued, 0);
    expect(scheduler.quarantined, 0);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
