import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:test/test.dart';

void main() {
  test('minimal source completes the full production Plugin API-v1 flow', () async {
    final wire = PluginWireProtocolRegistry.builtIn();
    final api = PluginApiRegistry(
      adapters: const [D4rtPluginApiV1Profile()],
      wireProtocols: wire,
    );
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
      currentLocale: () => LocaleTag.tryParse('en')!,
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
    expect((responses['search']!.result! as Map<String, Object?>)['items'], isNotEmpty);
    expect(responses['getInitialReadUrl']!.result, 'https://example.com/read/minimal-title');
    expect(scheduler.active, 0);
    expect(scheduler.queued, 0);
    expect(scheduler.quarantined, 0);
  }, timeout: const Timeout(Duration(minutes: 4)));
  test(
    'Windows OS key protects interpreted host state across reopen and explicit recovery',
    () async {
      final directory = await Directory.systemTemp.createTemp('m5-os-backed-host-');
      final secure = _IsolatedOSKeys('m5-${DateTime.now().microsecondsSinceEpoch}');
      final locale = LocaleTag.tryParse('en-US')!;
      var host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => locale,
      );
      try {
        final api = PluginApiRegistry(
          adapters: const [D4rtPluginApiV1Profile()],
          wireProtocols: PluginWireProtocolRegistry.builtIn(),
        );
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final inspection =
            await PluginPackageInspector(
              manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
              apiRegistry: api,
              adapterRegistry: adapters,
            ).inspect(
              MemoryPluginPackageReader(
                files: {
                  pluginManifestPath: utf8.encode(
                    jsonEncode({
                      'manifestVersion': 1,
                      'id': 'dev.shinga.windows-host-smoke',
                      'name': 'Windows Host Smoke',
                      'version': '1.0.0',
                      'pluginApiVersion': 1,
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
        host.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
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
              apiRegistry: api,
              adapters: adapters,
              scheduler: PluginInvocationScheduler(),
              hostCapabilities: service,
              currentLocale: () => locale,
            ).invoke(
              artifact: valid.artifact,
              invocationId: invocationId,
              method: 'search',
              params: {
                'filters': {
                  'types': <Object?>[],
                  'statuses': <Object?>[],
                  'genres': <Object?>[],
                  'categories': <Object?>[],
                },
              },
              limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
            );
        final first = await invoke(host, 'windows-first');
        expect(first.isSuccess, isTrue, reason: first.error?.code);
        expect(first.result, {
          'items': <Object?>[],
          'nextContinuation': {
            'savedName': 'retained',
            'locale': 'en-US',
          },
        });
        expect(host.readLogs(installation).entries.single.message, 'secret [REDACTED]');
        await host.dispose();
        host = PluginHostPersistence(
          directory: directory,
          secureStorage: secure,
          currentLocale: () => locale,
        )..bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        expect(host.readLogs(installation).entries, isEmpty);
        expect((await invoke(host, 'windows-reopened')).isSuccess, isTrue);
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'durable'}),
            null,
          ),
          {
            'value': {'name': 'retained'},
          },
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
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'durable'}),
            null,
          ),
          {
            'value': {'name': 'retained'},
          },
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
  test(
    'Android OS key survives interpreted calls and reopen; confirmed loss keeps ordinary data',
    () async {
      final directory = await Directory.systemTemp.createTemp('m5-android-host-');
      final secure = _IsolatedOSKeys('m5-android-${DateTime.now().microsecondsSinceEpoch}');
      final locale = LocaleTag.tryParse('en-US')!;
      var host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => locale,
      );
      try {
        final api = PluginApiRegistry(
          adapters: const [D4rtPluginApiV1Profile()],
          wireProtocols: PluginWireProtocolRegistry.builtIn(),
        );
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final inspection =
            await PluginPackageInspector(
              manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
              apiRegistry: api,
              adapterRegistry: adapters,
            ).inspect(
              MemoryPluginPackageReader(
                files: {
                  pluginManifestPath: utf8.encode(
                    jsonEncode({
                      'manifestVersion': 1,
                      'id': 'dev.shinga.android-host-smoke',
                      'name': 'Android Host Smoke',
                      'version': '1.0.0',
                      'pluginApiVersion': 1,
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
        host.bind(valid.artifact, valid.manifest, installation, platform: 'android');
        final initial = await host.readSettings(installation, valid.manifest);
        await host.patchSettings(
          installation,
          valid.manifest,
          expectedRevision: initial.revision,
          changes: const [ReplacePluginSecret('token', 'android-protected-value')],
        );
        Future<PluginInvocationResponse> invoke(PluginHostPersistence service, String id) =>
            PluginRuntimeExecutor(
              apiRegistry: api,
              adapters: adapters,
              scheduler: PluginInvocationScheduler(),
              hostCapabilities: service,
              currentLocale: () => locale,
            ).invoke(
              artifact: valid.artifact,
              invocationId: id,
              method: 'search',
              params: {
                'filters': {
                  'types': <Object?>[],
                  'statuses': <Object?>[],
                  'genres': <Object?>[],
                  'categories': <Object?>[],
                },
              },
              limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 10)),
            );
        final first = await invoke(host, 'android-first');
        expect(first.isSuccess, isTrue, reason: first.error?.code);
        expect(first.result, {
          'items': <Object?>[],
          'nextContinuation': {'savedName': 'retained', 'locale': 'en-US'},
        });
        expect(host.readLogs(installation).entries.single.message, 'secret [REDACTED]');
        await host.dispose();
        host = PluginHostPersistence(
          directory: directory,
          secureStorage: secure,
          currentLocale: () => locale,
        )..bind(valid.artifact, valid.manifest, installation, platform: 'android');
        expect(host.readLogs(installation).entries, isEmpty);
        expect((await invoke(host, 'android-reopened')).isSuccess, isTrue);
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'durable'}),
            null,
          ),
          {
            'value': {'name': 'retained'},
          },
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
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'durable'}),
            null,
          ),
          {
            'value': {'name': 'retained'},
          },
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
