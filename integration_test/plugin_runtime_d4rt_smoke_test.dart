import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // This case reads host-side fixtures; device storage is exercised below.
  testWidgets(
    'minimal source completes the full production Plugin API-v1 flow',
    (tester) async {
      const api = D4rtPluginApiV1Profile();
      final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
      final catalog = PluginProfileCatalog(apiAdapter: api, runtimeAdapters: adapters);
      final inspector = PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        catalog: catalog,
      );
      final inspected = await inspector.inspect(
        DirectoryPluginPackageReader(
          Directory('packages/plugin_runtime_d4rt/integration_test/fixtures/minimal_source'),
        ),
      );
      expect(
        inspected,
        isA<ValidPluginPackage>(),
        reason: inspected.diagnostics.map((item) => '${item.code}: ${item.message}').join('\n'),
      );
      final artifact = (inspected as ValidPluginPackage).artifact;
      final scheduler = PluginInvocationScheduler();
      final executor = PluginRuntimeExecutor(
        catalog: catalog,
        scheduler: scheduler,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      final cases = <String, Object?>{
        'getSearchSchema': null,
        'search': SourceSearchRequest(
          query: 'minimal',
          values: {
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
          },
          sort: SourceSortSelection(id: 'chapters', direction: SourceSortDirection.descending),
        ),
        'getTitle': SourceTitleId('minimal-title'),
        'getHome': null,
        'getInitialReadUrl': SourceTitleId('minimal-title'),
      };

      final responses = <String, PluginInvocationResponse>{};
      for (final entry in cases.entries) {
        responses[entry.key] = await executor.invoke(
          artifact: artifact,
          invocationId: 'smoke-${entry.key}',
          method: entry.key,
          params: entry.value,
          limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
        );
      }

      for (final entry in responses.entries) {
        expect(
          entry.value.isSuccess,
          isTrue,
          reason: '${entry.key}: ${entry.value.error?.category.name}/${entry.value.error?.code}',
        );
      }
      final schema = responses['getSearchSchema']!.result! as SourceSearchSchema;
      expect(schema.sections.map((item) => item.id), ['content', 'publication', 'period']);
      final firstPage = responses['search']!.result! as SourceSearchResult;
      expect(firstPage.items.map((item) => item.id.value), ['second-title']);
      final cursor = firstPage.nextContinuation! as Map<String, Object?>;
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
      final resumed = await executor.invoke(
        artifact: artifact,
        invocationId: 'smoke-resumed',
        method: 'search',
        params: SourceSearchRequest(
          query: (cases['search']! as SourceSearchRequest).query,
          values: (cases['search']! as SourceSearchRequest).values,
          sort: (cases['search']! as SourceSearchRequest).sort,
          continuation: cursor,
        ),
        limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
      );
      expect(resumed.isSuccess, isTrue, reason: resumed.error?.code);
      final lastPage = resumed.result! as SourceSearchResult;
      expect(lastPage.items.map((item) => item.id.value), ['minimal-title']);
      expect(lastPage.nextContinuation, isNull);
      final queryOnly = await executor.invoke(
        artifact: artifact,
        invocationId: 'smoke-query-only',
        method: 'search',
        params: SourceSearchRequest(query: 'minimal'),
        limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
      );
      expect(queryOnly.isSuccess, isTrue, reason: queryOnly.error?.code);
      final global = queryOnly.result! as SourceSearchResult;
      expect(global.items.map((item) => item.id.value), ['minimal-title']);
      expect(
        Uri.parse((global.nextContinuation! as Map<String, Object?>)['uri']! as String)
            .queryParameters,
        {'q': 'minimal'},
      );
      expect(
        responses['getInitialReadUrl']!.result,
        Uri.parse('https://example.com/read/minimal-title'),
      );
      await _requirePhysicalRelease(scheduler);
      expect(scheduler.active, 0);
      expect(scheduler.queued, 0);
      expect(scheduler.quarantined, 0);
    },
    skip: Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 4)),
  );
  testWidgets(
    'Windows OS key protects interpreted host state across reopen and explicit recovery',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp('m5-os-backed-host-');
      final secure = _IsolatedOSKeys('m5-${DateTime.now().microsecondsSinceEpoch}');
      final locale = LocaleTag.tryParse('en-US')!;
      var host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => locale,
      );
      try {
        const api = D4rtPluginApiV1Profile();
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final catalog = PluginProfileCatalog(apiAdapter: api, runtimeAdapters: adapters);
        final inspection =
            await PluginPackageInspector(
              manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
              catalog: catalog,
            ).inspect(
              MemoryPluginPackageReader(
                files: {
                  pluginManifestPath: utf8.encode(
                    jsonEncode({
                      'manifestVersion': 1,
                      'id': 'dev.example.windows-host-smoke',
                      'name': 'Windows Host Smoke',
                      'version': '1.0.0',
                      'pluginApiVersion': '>=1.0.0 <2.0.0',
                      'entry': 'index.dart',
                      'settings': [
                        {
                          'id': 'token',
                          'type': 'secret',
                          'label': {'en': 'Token'},
                          'required': true,
                        },
                        {
                          'id': 'name',
                          'type': 'text',
                          'label': {'en': 'Name'},
                          'defaultValue': 'retained',
                        },
                      ],
                    }),
                  ),
                  'index.dart': utf8.encode(r'''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final token = await context.settings.get<String>('token');
    await context.storage.set('durable', {'name': await context.settings.get<String>('name')});
    final stored = await context.storage.get('durable');
    context.logger.info('secret $token');
    return SourceSearchResult(items: const [], nextContinuation: {
      'savedName': (stored as Map)['name'], 'locale': context.runtimeInfo.locale.value,
    });
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      throw const SourceNotFoundException();
}
'''),
                },
              ),
            );
        expect(inspection, isA<ValidPluginPackage>());
        final valid = inspection as ValidPluginPackage;
        final installation = host.newInstallationId();
        host.bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        final initial = await host.readSettings(installation, valid.manifest);
        await host.patchSettings(
          installation,
          valid.manifest,
          expectedRevision: initial.revision,
          changes: const [ReplacePluginSecret('token', 'os-protected-value')],
        );
        Future<PluginInvocationResponse> invoke(
          PluginHostPersistence service,
          String invocationId,
        ) =>
            PluginRuntimeExecutor(
              catalog: catalog,
              scheduler: PluginInvocationScheduler(),
              hostCapabilities: service,
              currentLocale: () => locale,
            ).invoke(
              artifact: valid.artifact,
              invocationId: invocationId,
              method: 'search',
              params: SourceSearchRequest(),
              limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
            );
        final first = await invoke(host, 'windows-first');
        expect(first.isSuccess, isTrue, reason: first.error?.code);
        final firstPage = first.result! as SourceSearchResult;
        expect(firstPage.items, isEmpty);
        expect(firstPage.nextContinuation, {'savedName': 'retained', 'locale': 'en-US'});
        expect(host.readLogs(installation).entries.single.message, 'secret [REDACTED]');
        await host.dispose();
        host = PluginHostPersistence(
          directory: directory,
          secureStorage: secure,
          currentLocale: () => locale,
        )..bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        expect(host.readLogs(installation).entries, isEmpty);
        expect((await invoke(host, 'windows-reopened')).isSuccess, isTrue);
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('durable'),
            null,
          ),
          _success({'name': 'retained'}),
        );
        await secure.clear();
        await expectLater(host.prepare(valid.artifact, null), throwsA(isA<PluginKeyUnavailable>()));
        await host.recoverLostKey(confirmed: true);
        final recovered = await host.readSettings(installation, valid.manifest);
        expect(recovered.secretsPresent, isEmpty);
        expect(recovered.values['name'], 'retained');
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('durable'),
            null,
          ),
          _success({'name': 'retained'}),
        );
      } finally {
        await host.dispose();
        await secure.clear();
        await directory.delete(recursive: true);
      }
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 4)),
  );
  testWidgets(
    'Android OS key survives interpreted calls and reopen; confirmed loss keeps ordinary data',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp('m5-android-host-');
      final secure = _IsolatedOSKeys('m5-android-${DateTime.now().microsecondsSinceEpoch}');
      final locale = LocaleTag.tryParse('en-US')!;
      var host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => locale,
      );
      try {
        const api = D4rtPluginApiV1Profile();
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final catalog = PluginProfileCatalog(apiAdapter: api, runtimeAdapters: adapters);
        final inspection =
            await PluginPackageInspector(
              manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
              catalog: catalog,
            ).inspect(
              MemoryPluginPackageReader(
                files: {
                  pluginManifestPath: utf8.encode(
                    jsonEncode({
                      'manifestVersion': 1,
                      'id': 'dev.example.android-host-smoke',
                      'name': 'Android Host Smoke',
                      'version': '1.0.0',
                      'pluginApiVersion': '>=1.0.0 <2.0.0',
                      'entry': 'index.dart',
                      'settings': [
                        {
                          'id': 'token',
                          'type': 'secret',
                          'label': {'en': 'Token'},
                          'required': true,
                        },
                        {
                          'id': 'name',
                          'type': 'text',
                          'label': {'en': 'Name'},
                          'defaultValue': 'retained',
                        },
                      ],
                    }),
                  ),
                  'index.dart': utf8.encode(r'''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final token = await context.settings.get<String>('token');
    final name = await context.settings.get<String>('name');
    await context.storage.set('durable', {'name': name});
    final saved = await context.storage.get('durable');
    context.logger.info('secret $token');
    return SourceSearchResult(items: const [], nextContinuation: {
      'savedName': (saved as Map)['name'], 'locale': context.runtimeInfo.locale.value,
    });
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      throw const SourceNotFoundException();
}
'''),
                },
              ),
            );
        expect(inspection, isA<ValidPluginPackage>());
        final valid = inspection as ValidPluginPackage;
        final installation = host.newInstallationId();
        host.bindings.bind(valid.artifact, valid.manifest, installation, platform: 'android');
        final initial = await host.readSettings(installation, valid.manifest);
        await host.patchSettings(
          installation,
          valid.manifest,
          expectedRevision: initial.revision,
          changes: const [ReplacePluginSecret('token', 'android-protected-value')],
        );
        Future<PluginInvocationResponse> invoke(PluginHostPersistence service, String id) =>
            PluginRuntimeExecutor(
              catalog: catalog,
              scheduler: PluginInvocationScheduler(),
              hostCapabilities: service,
              currentLocale: () => locale,
            ).invoke(
              artifact: valid.artifact,
              invocationId: id,
              method: 'search',
              params: SourceSearchRequest(),
              limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
            );
        final first = await invoke(host, 'android-first');
        expect(first.isSuccess, isTrue, reason: first.error?.code);
        final firstPage = first.result! as SourceSearchResult;
        expect(firstPage.items, isEmpty);
        expect(firstPage.nextContinuation, {'savedName': 'retained', 'locale': 'en-US'});
        expect(host.readLogs(installation).entries.single.message, 'secret [REDACTED]');
        await host.dispose();
        host = PluginHostPersistence(
          directory: directory,
          secureStorage: secure,
          currentLocale: () => locale,
        )..bindings.bind(valid.artifact, valid.manifest, installation, platform: 'android');
        expect(host.readLogs(installation).entries, isEmpty);
        expect((await invoke(host, 'android-reopened')).isSuccess, isTrue);
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('durable'),
            null,
          ),
          _success({'name': 'retained'}),
        );
        await secure.clear();
        await expectLater(host.prepare(valid.artifact, null), throwsA(isA<PluginKeyUnavailable>()));
        await host.recoverLostKey(confirmed: true);
        final recovered = await host.readSettings(installation, valid.manifest);
        expect(recovered.secretsPresent, isEmpty);
        expect(recovered.values['name'], 'retained');
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('durable'),
            null,
          ),
          _success({'name': 'retained'}),
        );
      } finally {
        await host.dispose();
        await secure.clear();
        await directory.delete(recursive: true);
      }
    },
    skip: !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

Future<void> _requirePhysicalRelease(PluginInvocationScheduler scheduler) async {
  final cancellation = PluginCancellationController();
  final held = <PluginSchedulerLease>[];
  try {
    // Hold every slot simultaneously: logical responses are not exit evidence.
    for (var index = 0; index < scheduler.maxConcurrent; index++) {
      final decision = await scheduler
          .schedule('physical-release-probe', cancellationToken: cancellation.token)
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
  expect(scheduler.active, 0);
  expect(scheduler.queued, 0);
  expect(scheduler.quarantined, 0);
}

final class _IsolatedOSKeys extends FlutterSecureStorage {
  _IsolatedOSKeys(this.prefix);
  final String prefix;
  final FlutterSecureStorage _delegate = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: false,
      storageNamespace: 'shinga_plugin_key',
    ),
  );
  String _key(String key) => '$prefix-$key';

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _delegate.read(key: _key(key));

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _delegate.write(key: _key(key), value: value);

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => _delegate.delete(key: _key(key));

  Future<void> clear() => _delegate.delete(key: _key('plugin_device_key_v1'));
}

Matcher _success(Object? value) =>
    isA<PluginStorageSuccess>().having((outcome) => outcome.value, 'value', value);
