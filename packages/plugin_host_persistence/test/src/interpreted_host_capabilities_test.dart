import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'interpreted provider reads a frozen secret and commits sequential and parallel host calls',
    () async {
      final dir = await Directory.systemTemp.createTemp('interpreted-host-m5-');
      var effectiveLocale = LocaleTag.tryParse('en-US')!;
      final keys = _MemoryKeys();
      var host = PluginHostPersistence(
        directory: dir,
        secureStorage: keys,
        currentLocale: () => effectiveLocale,
      );
      try {
        const source = r'''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    if (request.query == 'reopened') {
      final name = await context.settings.get<String>('name');
      final secret = await context.settings.get<String>('token');
      final stored = (await context.storage.get('first')) as Map;
      return SourceSearchResult(items: const [], nextContinuation: {
        'name': name,
        'secretMatches': secret == 'sensitive-marker',
        'storedName': stored['name'],
        'storedHasNested': stored.containsKey('nested'),
        'storedNested': stored['nested'],
        'storedCount': stored.length,
      });
    }
    if (request.query == 'snapshot') {
      final before = await context.settings.get<String>('name');
      context.logger.info('snapshot-ready');
      await Future.delayed(const Duration(milliseconds: 250));
      final after = await context.settings.get<String>('name');
      return SourceSearchResult(items: const [], nextContinuation: {
        'before': before, 'after': after,
      });
    }
    if (request.query == 'pending-limit') {
      await Future.wait(List.generate(17, (index) => context.storage.has('key-$index')));
    }
    var phase = 0;
    try {
    final name = await context.settings.get<String>('name');
    final secret = await context.settings.get<String>('token');
    phase = 1;
    var unknown = '';
    var wrongType = '';
    var invalidJson = '';
    try { await context.settings.get<String>('not-declared'); }
    on SourceSettingsException catch (error) { unknown = error.code; }
    try { await context.settings.get<bool>('name'); }
    on SourceSettingsException catch (error) { wrongType = error.code; }
    try { await context.storage.set('invalid', Object()); }
    on SourceStorageException catch (error) { invalidJson = error.code; }
    phase = 2;
    final unset = await context.settings.get<String>('optional');
    phase = 21;
    final tags = await context.settings.get<List<String>>('tags');
    var immutable = false;
    try { tags!.add('red'); } catch (_) { immutable = true; }
    phase = 3;
    await context.storage.set('first', {'name': name, 'nested': null});
    final values = await Future.wait([
      context.storage.get('first'),
      context.storage.get('missing'),
    ]);
    phase = 4;
    context.logger.info('value: $secret', {'nested': ['token:$secret']});
    for (var i = 0; i < 105; i++) {
      context.logger.debug('tick-$i');
    }
    phase = 5;
    final missing = await context.storage.has('missing');
    return SourceSearchResult(items: const [], nextContinuation: {
      'name': (values[0] as Map)['name'],
      'missing': values[1],
      'hasMissing': missing,
      'platform': context.runtimeInfo.platform,
      'locale': context.runtimeInfo.locale.value,
      'supported': context.runtimeInfo.capabilities.contains('storage'),
      'unknown': unknown, 'wrongType': wrongType, 'invalidJson': invalidJson,
      'unset': unset, 'tags': tags, 'immutable': immutable,
    });
    } catch (error) {
      return SourceSearchResult(items: const [], nextContinuation: {'phase': phase, 'error': error is SourceSettingsException ? error.code : '$error'});
    }
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      throw const SourceNotFoundException();
}
''';
        final manifestJson = jsonEncode({
          'manifestVersion': 1,
          'id': 'dev.shinga.host-fixture',
          'name': 'Host Fixture',
          'version': '1.0.0',
          'pluginApiVersion': 1,
          'entry': 'index.dart',
          'settings': [
            {
              'id': 'name',
              'type': 'text',
              'label': {'en': 'Name'},
              'defaultValue': 'author',
            },
            {
              'id': 'token',
              'type': 'secret',
              'label': {'en': 'Token'},
              'required': true,
            },
            {
              'id': 'optional',
              'type': 'text',
              'label': {'en': 'Optional'},
            },
            {
              'id': 'tags',
              'type': 'multiSelect',
              'label': {'en': 'Tags'},
              'options': [
                {
                  'value': 'red',
                  'label': {'en': 'Red'},
                },
                {
                  'value': 'blue',
                  'label': {'en': 'Blue'},
                },
              ],
              'defaultValue': <String>[],
            },
          ],
        });
        final api = PluginApiRegistry(
          adapters: const [D4rtPluginApiV1Profile()],
          wireProtocols: PluginWireProtocolRegistry.builtIn(),
        );
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final inspector = PluginPackageInspector(
          manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
          apiRegistry: api,
          adapterRegistry: adapters,
        );
        final inspection = await inspector.inspect(
          MemoryPluginPackageReader(
            files: {
              pluginManifestPath: utf8.encode(manifestJson),
              'index.dart': utf8.encode(source),
            },
          ),
        );
        expect(
          inspection,
          isA<ValidPluginPackage>(),
          reason: inspection.diagnostics
              .map((diagnostic) => '${diagnostic.code}: ${diagnostic.message}')
              .join(','),
        );
        final valid = inspection as ValidPluginPackage;
        final installation = host.newInstallationId();
        host.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        final executor = PluginRuntimeExecutor(
          apiRegistry: api,
          adapters: adapters,
          scheduler: PluginInvocationScheduler(),
          hostCapabilities: host,
          currentLocale: () => effectiveLocale,
        );
        Future<PluginInvocationResponse> invoke(String id, {String? query}) => executor.invoke(
          artifact: valid.artifact,
          invocationId: id,
          method: 'search',
          params: {
            'query': ?query,
            'filters': {
              'types': <Object?>[],
              'statuses': <Object?>[],
              'genres': <Object?>[],
              'categories': <Object?>[],
            },
          },
          limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 8)),
        );
        final missingConfiguration = await invoke('before-secret');
        expect(missingConfiguration.error?.code, 'configuration-required');
        final original = await host.readSettings(installation, valid.manifest);
        await host.patchSettings(
          installation,
          valid.manifest,
          expectedRevision: original.revision,
          changes: const [ReplacePluginSecret('token', 'sensitive-marker')],
        );
        // Binding the installation did not freeze the app locale.
        effectiveLocale = LocaleTag.tryParse('ru-RU')!;
        final result = await invoke('with-secret');
        expect(result.isSuccess, isTrue, reason: result.error?.code);
        expect(result.result, {
          'items': <Object?>[],
          'nextContinuation': {
            'name': 'author',
            'missing': null,
            'hasMissing': false,
            'platform': 'windows',
            'locale': 'ru-RU',
            'supported': true,
            'unknown': 'settings.unknown_id',
            'wrongType': 'settings.invalid_type',
            'invalidJson': 'storage.invalid_value',
            'unset': null,
            'tags': <String>[],
            'immutable': true,
          },
        });
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'first'}),
            null,
          ),
          {
            'value': {'name': 'author', 'nested': null},
          },
        );
        final entries = host.readLogs(installation).entries;
        expect(entries.where((entry) => entry.level == 'info').single.message, 'value: [REDACTED]');
        expect(entries.where((entry) => entry.level == 'info').single.details, {
          'nested': ['token:[REDACTED]'],
        });
        expect(
          host.readLogs(installation).entries.where((entry) => entry.level == 'debug'),
          hasLength(99),
        );
        expect(host.readLogs(installation).droppedCount, 6);
        final rejected = await invoke('rejected-pending', query: 'pending-limit');
        expect(rejected.error?.category, PluginErrorCategory.protocolViolation);
        expect(rejected.error?.code, 'host_call.protocol_invalid');
        final oldInvocation = invoke('snapshot-old', query: 'snapshot');
        var ready = false;
        for (var tick = 0; tick < 200; tick++) {
          if (host
              .readLogs(installation)
              .entries
              .any((entry) => entry.message == 'snapshot-ready')) {
            ready = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ready, isTrue);
        final view = await host.readSettings(installation, valid.manifest);
        await host.patchSettings(
          installation,
          valid.manifest,
          expectedRevision: view.revision,
          changes: const [SetPluginSetting('name', 'revised')],
        );
        expect((await oldInvocation).result, {
          'items': <Object?>[],
          'nextContinuation': {'before': 'author', 'after': 'author'},
        });
        expect((await invoke('snapshot-new', query: 'snapshot')).result, {
          'items': <Object?>[],
          'nextContinuation': {'before': 'revised', 'after': 'revised'},
        });
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageHas, {'key': 'key-0'}),
            null,
          ),
          {
            'value': false,
          },
        );
        final beforeFailure = await host.readSettings(installation, valid.manifest);
        await expectLater(
          host.patchSettings(
            installation,
            valid.manifest,
            expectedRevision: beforeFailure.revision,
            changes: const [
              SetPluginSetting('name', 'must-not-persist'),
              ReplacePluginSecret('token', 'must-not-replace'),
              SetPluginSetting('tags', ['red', 'red']),
            ],
          ),
          throwsA(isA<PluginSettingsInvalid>()),
        );
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'first'}),
            null,
          ),
          {
            'value': {'name': 'author', 'nested': null},
          },
        );
        // A new coordinator must read durable ordinary values, ciphertext and
        // storage through the inspected-artifact -> executor -> worker route.
        await host.dispose();
        host = PluginHostPersistence(
          directory: dir,
          secureStorage: keys,
          currentLocale: () => effectiveLocale,
        )..bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'first'}),
            null,
          ),
          {
            'value': {'name': 'author', 'nested': null},
          },
        );
        final reopenedExecutor = PluginRuntimeExecutor(
          apiRegistry: api,
          adapters: adapters,
          scheduler: PluginInvocationScheduler(),
          hostCapabilities: host,
          currentLocale: () => effectiveLocale,
        );
        final reopened = await reopenedExecutor.invoke(
          artifact: valid.artifact,
          invocationId: 'reopened',
          method: 'search',
          params: {
            'query': 'reopened',
            'filters': {
              'types': <Object?>[],
              'statuses': <Object?>[],
              'genres': <Object?>[],
              'categories': <Object?>[],
            },
          },
          limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 8)),
        );
        expect(reopened.isSuccess, isTrue, reason: reopened.error?.code);
        expect(reopened.result, {
          'items': <Object?>[],
          'nextContinuation': {
            'name': 'revised',
            'secretMatches': true,
            'storedName': 'author',
            'storedHasNested': true,
            'storedNested': null,
            'storedCount': 2,
          },
        });
      } finally {
        await host.dispose();
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test('parallel interpreted plugins keep settings, secrets, storage and logs isolated', () async {
    final dir = await Directory.systemTemp.createTemp('host-isolation-m5-');
    final host = PluginHostPersistence(
      directory: dir,
      secureStorage: _MemoryKeys(),
      currentLocale: () => LocaleTag.tryParse('en-US')!,
    );
    try {
      const source = r'''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final name = await context.settings.get<String>('name');
    final token = await context.settings.get<String>('token');
    await context.storage.set('owner', {'name': name});
    final saved = await context.storage.get('owner');
    context.logger.warn('secret $token');
    return SourceSearchResult(items: const [], nextContinuation: {
      'owner': (saved as Map)['name'],
      'ownSecret': token == '$name-secret',
    });
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      throw const SourceNotFoundException();
}
''';
      final api = PluginApiRegistry(
        adapters: const [D4rtPluginApiV1Profile()],
        wireProtocols: PluginWireProtocolRegistry.builtIn(),
      );
      final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
      final inspector = PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        apiRegistry: api,
        adapterRegistry: adapters,
      );
      final installs = <String, (ValidPluginPackage, String)>{};
      for (final name in ['alpha', 'beta']) {
        final inspection = await inspector.inspect(
          MemoryPluginPackageReader(
            files: {
              pluginManifestPath: utf8.encode(
                jsonEncode({
                  'manifestVersion': 1,
                  'id': 'dev.shinga.$name',
                  'name': name,
                  'version': '1.0.0',
                  'pluginApiVersion': 1,
                  'entry': 'index.dart',
                  'settings': [
                    {
                      'id': 'name',
                      'type': 'text',
                      'label': {'en': 'Name'},
                    },
                    {
                      'id': 'token',
                      'type': 'secret',
                      'label': {'en': 'Token'},
                      'required': true,
                    },
                  ],
                }),
              ),
              'index.dart': utf8.encode(source),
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
          changes: [
            SetPluginSetting('name', name),
            ReplacePluginSecret('token', '$name-secret'),
          ],
        );
        installs[name] = (valid, installation);
      }
      final scheduler = PluginInvocationScheduler();
      final executor = PluginRuntimeExecutor(
        apiRegistry: api,
        adapters: adapters,
        scheduler: scheduler,
        hostCapabilities: host,
        currentLocale: () => LocaleTag.tryParse('en-US')!,
      );
      final results = await Future.wait([
        for (final name in ['alpha', 'beta'])
          executor.invoke(
            artifact: installs[name]!.$1.artifact,
            invocationId: 'isolation-$name',
            method: 'search',
            params: {
              'filters': {
                'types': <Object?>[],
                'statuses': <Object?>[],
                'genres': <Object?>[],
                'categories': <Object?>[],
              },
            },
            limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 8)),
          ),
      ]);
      for (final (index, name) in ['alpha', 'beta'].indexed) {
        expect(results[index].isSuccess, isTrue, reason: results[index].error?.code);
        expect(results[index].result, {
          'items': <Object?>[],
          'nextContinuation': {'owner': name, 'ownSecret': true},
        });
        final id = installs[name]!.$2;
        expect(host.readLogs(id).entries.single.message, 'secret [REDACTED]');
        expect(
          await host.storage(
            id,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'owner'}),
            null,
          ),
          {
            'value': {'name': name},
          },
        );
      }
      expect(scheduler.active, 0);
      expect(dir.listSync().where((file) => file.path.endsWith('.sqlite')), hasLength(2));
    } finally {
      await host.dispose();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
  test(
    'interpreted native identity spoof cannot dispatch or overwrite installation storage',
    () async {
      final dir = await Directory.systemTemp.createTemp('native-host-spoof-');
      final host = PluginHostPersistence(
        directory: dir,
        secureStorage: _MemoryKeys(),
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      try {
        const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    await __shingaHost('storage.set', {
      'key': 'protected',
      'value': 'forged',
      'installationId': 'foreign',
    });
    return SourceSearchResult(items: const []);
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      throw const SourceNotFoundException();
}
''';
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
                      'id': 'dev.shinga.native-spoof',
                      'name': 'Native spoof fixture',
                      'version': '1.0.0',
                      'pluginApiVersion': 1,
                      'entry': 'index.dart',
                    }),
                  ),
                  'index.dart': utf8.encode(source),
                },
              ),
            );
        expect(
          inspection,
          isA<ValidPluginPackage>(),
          reason: inspection.diagnostics.map((d) => d.code).join(','),
        );
        final valid = inspection as ValidPluginPackage;
        final installation = host.newInstallationId();
        host.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        await host.storage(
          installation,
          const PluginStorageCommand(PluginHostOperation.storageSet, {
            'key': 'protected',
            'value': 'unchanged',
          }),
          null,
        );
        final observed = _DispatchCountingHost(host);
        final scheduler = PluginInvocationScheduler();
        final response =
            await PluginRuntimeExecutor(
              apiRegistry: api,
              adapters: adapters,
              scheduler: scheduler,
              hostCapabilities: observed,
              currentLocale: () => LocaleTag.tryParse('en')!,
            ).invoke(
              artifact: valid.artifact,
              invocationId: 'native-spoof',
              method: 'search',
              params: {
                'filters': {
                  'types': <Object?>[],
                  'statuses': <Object?>[],
                  'genres': <Object?>[],
                  'categories': <Object?>[],
                },
              },
              limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 8)),
            );

        expect(response.error?.category, PluginErrorCategory.protocolViolation);
        expect(response.error?.code, 'host_call.protocol_invalid');
        expect(observed.storageCalls, 0);
        expect(
          await host.storage(
            installation,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'protected'}),
            null,
          ),
          {'value': 'unchanged'},
        );
        expect(scheduler.active, 0);
      } finally {
        await host.dispose();
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

final class _DispatchCountingHost implements PluginHostCapabilities {
  _DispatchCountingHost(this.host);

  final PluginHostPersistence host;
  int storageCalls = 0;

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) async {
    final session = await host.prepare(artifact, cancellationToken);
    return session == null ? null : _DispatchCountingSession(this, session);
  }
}

final class _DispatchCountingSession implements PluginHostSession {
  const _DispatchCountingSession(this.owner, this.delegate);

  final _DispatchCountingHost owner;
  final PluginHostSession delegate;

  @override
  Map<String, Object?> get snapshot => delegate.snapshot;

  @override
  Future<Object?> call(PluginStorageCommand command, PluginCancellationToken? cancellationToken) {
    owner.storageCalls++;
    return delegate.call(command, cancellationToken);
  }

  @override
  bool log(String level, String message, Object? details, String invocationId, int callId) =>
      delegate.log(level, message, details, invocationId, callId);

  @override
  void dropLogs(int count) => delegate.dropLogs(count);

  @override
  void capture(String code, String invocationId, [int? callId]) =>
      delegate.capture(code, invocationId, callId);
}

final class _MemoryKeys extends FlutterSecureStorage {
  String? value;
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => value;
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
  }) async {
    this.value = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    value = null;
  }
}
