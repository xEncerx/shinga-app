import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutor, QueryInterceptor;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_host_persistence/src/device_secret_vault.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';

const _deadline = Duration(seconds: 5);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final retyped in [false, true]) {
    for (final unavailable in [false, true]) {
      for (final operation in ['readSettings', 'ordinary patch', 'prepare']) {
        test('$operation gates ${retyped ? 'retyped' : 'stale'} ciphertext across '
            '${unavailable ? 'unavailable key service' : 'recovery rediscovery'}', () async {
          final directory = await Directory.systemTemp.createTemp('vault-settings-');
          final keys = _ControlledKeys();
          final queries = _SettingsQueries();
          final host = PluginHostPersistence(
            directory: directory,
            secureStorage: keys,
            currentLocale: () => LocaleTag.tryParse('en')!,
          );
          try {
            await runZoned(() async {
              final id = host.newInstallationId();
              final independent = host.newInstallationId();
              final original = _manifest([
                _setting('name', 'text', defaultValue: 'default'),
                _setting('token', 'secret'),
              ]);
              final initial = await host.readSettings(id, original);
              final saved = await host.patchSettings(
                id,
                original,
                expectedRevision: initial.revision,
                changes: const [
                  SetPluginSetting('name', 'retained'),
                  ReplacePluginSecret('token', 'old-secret'),
                ],
              );
              final changed = _manifest([
                _setting('name', 'text', defaultValue: 'default'),
                if (retyped) _setting('token', 'boolean', defaultValue: false),
              ]);
              final artifact = await _artifact(changed);
              host.bindings.bind(artifact, changed, id, platform: 'windows');
              final readsBefore = keys.reads;
              keys
                ..value = null
                ..unavailable = unavailable
                ..pauseRead = true;
              final recovery = host.recoverLostKey(confirmed: true);
              final recoveryResult = unavailable
                  ? expectLater(recovery, throwsA(isA<PluginKeyUnavailable>()))
                  : recovery;
              await keys.readStarted.future.timeout(_deadline);
              queries.observe = true;
              var completed = false;
              final Future<Object?> pending;
              if (operation == 'readSettings') {
                pending = host.readSettings(id, changed);
              } else if (operation == 'ordinary patch') {
                // Recovery removes the ciphertext before rediscovery: no migration
                // revision remains. Failed recovery leaves a real migration first.
                pending = host.patchSettings(
                  id,
                  changed,
                  expectedRevision: saved.revision + (unavailable ? 1 : 0),
                  changes: const [SetPluginSetting('name', 'patched')],
                );
              } else {
                pending = host.prepare(artifact, null);
              }
              final observed = pending.then((value) {
                completed = true;
                return value;
              });
              await queries.secretDiscovery.future.timeout(_deadline);
              // FIFO storage access to the SAME installation must progress. It
              // cannot do so if discovery upgrades/holds its installation lock.
              expect(
                await host
                    .storage(id, PluginStorageCommand.get('barrier'), null)
                    .timeout(_deadline),
                isA<PluginStorageSuccess>(),
              );
              expect(completed, isFalse);
              expect(
                queries.ciphertextDeletes,
                0,
                reason: 'Read-only discovery may not delete before vault admission.',
              );
              final free = await host.readSettings(independent, changed).timeout(_deadline);
              expect(free.values['name'], 'default');
              expect(
                completed,
                isFalse,
                reason: 'Independent genuinely secret-free settings must not wait for the vault.',
              );
              if (operation == 'prepare') {
                final cancellation = PluginCancellationController();
                final cancelled = host.prepare(artifact, cancellation.token);
                // Another same-install FIFO barrier ensures its discovery scope
                // has ended before cancelling the queued vault ticket.
                await host
                    .storage(id, PluginStorageCommand.get('cancel-barrier'), null)
                    .timeout(_deadline);
                cancellation.cancel();
                expect(await cancelled.timeout(_deadline), isNull);
                expect(completed, isFalse);
                expect(queries.ciphertextDeletes, 0);
              }
              keys.release();
              await recoveryResult.timeout(_deadline);
              final result = await observed.timeout(_deadline);
              final expectedRevision =
                  saved.revision + (unavailable ? 1 : 0) + (operation == 'ordinary patch' ? 1 : 0);
              if (result is PluginSettingsView) {
                expect(result.revision, expectedRevision);
                expect(result.secretsPresent, isEmpty);
                expect(
                  result.values['name'],
                  operation == 'ordinary patch' ? 'patched' : 'retained',
                );
                expect(
                  result.migratedIds,
                  unavailable ? {'token'} : isEmpty,
                );
              } else {
                expect(result, isA<PluginHostSession>());
                final snapshot = (result! as PluginHostSession).snapshot;
                expect((await host.readSettings(id, changed)).revision, expectedRevision);
                expect(snapshot.settings['name']!.value, 'retained');
                expect(snapshot.settings['token']?.value, retyped ? false : null);
              }
              expect(
                keys.reads,
                readsBefore + 1,
                reason: 'Deleting ciphertext must not read a key or deny a missing key.',
              );
              expect(File('${directory.path}/recovery_pending').existsSync(), isFalse);
              expect(File('${directory.path}/key_initialized').existsSync(), isTrue);
              if (!unavailable) expect(base64Decode(keys.value!), hasLength(32));
              await host.dispose();
              final reopened = PluginHostPersistence(
                directory: directory,
                secureStorage: keys,
                currentLocale: () => LocaleTag.tryParse('en')!,
              );
              try {
                final durable = await reopened.readSettings(id, changed);
                expect(durable.revision, expectedRevision);
                expect(durable.secretsPresent, isEmpty);
                expect(durable.migratedIds, isEmpty);
                expect(
                  durable.values['name'],
                  operation == 'ordinary patch' ? 'patched' : 'retained',
                );
                if (retyped) expect(durable.values['token'], false);
                // Reading the old declaration proves the ciphertext is really
                // absent from SQLite, not merely hidden by the changed manifest.
                expect((await reopened.readSettings(id, original)).secretsPresent, isEmpty);
                expect(keys.reads, readsBefore + 1);
              } finally {
                await reopened.dispose();
              }
            }, zoneValues: {#pluginHostStorageTransaction: queries});
          } finally {
            keys.release();
            await host.dispose();
            await directory.delete(recursive: true);
          }
        });
      }
    }
  }

  test('patch owns caller list and selection aliases before waiting for the key', () async {
    final directory = await Directory.systemTemp.createTemp('settings-alias-');
    final keys = _ControlledKeys();
    final host = PluginHostPersistence(
      directory: directory,
      secureStorage: keys,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );
    try {
      final manifest = _manifest([
        _setting('token', 'secret'),
        _setting('tags', 'multiSelect', options: ['red', 'blue']),
      ]);
      final id = host.newInstallationId();
      final initial = await host.readSettings(id, manifest);
      final selected = ['blue', 'red'];
      final changes = <PluginSettingChange>[
        const ReplacePluginSecret('token', 'captured-secret'),
        SetPluginSetting('tags', selected),
      ];
      keys.pauseRead = true;
      final pending = host.patchSettings(
        id,
        manifest,
        expectedRevision: initial.revision,
        changes: changes,
      );
      await keys.readStarted.future.timeout(_deadline);
      selected
        ..clear()
        ..add('undeclared');
      changes
        ..clear()
        ..add(const RemovePluginSetting('token'));
      keys.release();
      final saved = await pending.timeout(_deadline);
      expect(saved.values['tags'], ['blue', 'red']);
      expect(saved.secretsPresent, {'token'});
      expect(() => (saved.values['tags']! as List).add('red'), throwsUnsupportedError);
      await host.dispose();
      final reopened = PluginHostPersistence(
        directory: directory,
        secureStorage: keys,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      try {
        final artifact = await _artifact(manifest);
        reopened.bindings.bind(artifact, manifest, id, platform: 'windows');
        final prepared = (await reopened.prepare(artifact, null))!;
        expect(prepared.snapshot.settings['tags']!.value, ['blue', 'red']);
        expect(prepared.snapshot.settings['token']!.value, 'captured-secret');
      } finally {
        await reopened.dispose();
      }
    } finally {
      keys.release();
      await host.dispose();
      await directory.delete(recursive: true);
    }
  });

  test(
    'settings validation keeps ordered key errors, CAS, required and default boundaries',
    () async {
      final directory = await Directory.systemTemp.createTemp('settings-validation-');
      final keys = _ControlledKeys();
      final host = PluginHostPersistence(
        directory: directory,
        secureStorage: keys,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      try {
        final manifest = _manifest([
          _setting('name', 'text', required: true, defaultValue: 'fallback'),
          _setting('token', 'secret', required: true),
          _setting('flag', 'boolean', defaultValue: false),
          _setting('count', 'num', defaultValue: 0),
          _setting('mode', 'select', options: ['red', 'blue']),
          _setting('tags', 'multiSelect', options: ['red', 'blue']),
        ]);
        final id = host.newInstallationId();
        final initial = await host.readSettings(id, manifest);
        expect(initial.overrideIds, isEmpty);
        expect(initial.values, {
          'name': 'fallback',
          'flag': false,
          'count': 0,
          'mode': 'red',
          'tags': <String>[],
        });
        final artifact = await _artifact(manifest);
        host.bindings.bind(artifact, manifest, id, platform: 'windows');
        expect(await host.prepare(artifact, null), isNull);
        final saved = await host.patchSettings(
          id,
          manifest,
          expectedRevision: initial.revision,
          changes: const [
            ReplacePluginSecret('token', ''),
            SetPluginSetting('name', ''),
            SetPluginSetting('count', 1.5),
            SetPluginSetting('flag', false),
            SetPluginSetting('mode', 'blue'),
            SetPluginSetting('tags', ['blue', 'red']),
          ],
        );
        expect(saved.overrideIds, {'name', 'flag', 'count', 'mode', 'tags'});
        expect(saved.overrideIds.clear, throwsUnsupportedError);
        expect((await host.readSettings(id, manifest)).overrideIds, saved.overrideIds);
        // Empty text/secret are present, not absent; finite fractional numbers
        // and ordered distinct selections are legal settings values.
        expect((await host.prepare(artifact, null))!.snapshot.settings['token']!.value, '');
        final invalid = <List<PluginSettingChange>>[
          [const SetPluginSetting('unknown', 'x')],
          [const SetPluginSetting('flag', true), const SetPluginSetting('flag', false)],
          [const SetPluginSetting('flag', 1)],
          [const SetPluginSetting('count', double.nan)],
          [const SetPluginSetting('count', double.infinity)],
          [const SetPluginSetting('mode', 'undeclared')],
          [
            const SetPluginSetting('tags', ['red', 'red']),
          ],
          [
            const SetPluginSetting('tags', ['undeclared']),
          ],
          [
            const SetPluginSetting('tags', ['red', 1]),
          ],
          [const SetPluginSetting('token', 'not-a-secret-intent')],
          [const ReplacePluginSecret('name', 'not-an-ordinary-intent')],
          [const RemovePluginSetting('token')],
        ];
        for (final changes in invalid) {
          await expectLater(
            host.patchSettings(id, manifest, expectedRevision: saved.revision, changes: changes),
            throwsA(isA<PluginSettingsInvalid>()),
          );
          final unchanged = await host.readSettings(id, manifest);
          expect(unchanged.revision, saved.revision);
          expect(unchanged.values, saved.values);
          expect(unchanged.secretsPresent, saved.secretsPresent);
        }
        keys.unavailable = true;
        final reads = keys.reads;
        await expectLater(
          host.patchSettings(
            id,
            manifest,
            expectedRevision: saved.revision - 1,
            changes: const [ReplacePluginSecret('token', 'x'), SetPluginSetting('flag', 'bad')],
          ),
          throwsA(isA<PluginSettingsConflict>()),
        );
        expect(keys.reads, reads, reason: 'CAS conflict precedes patch/key validation.');
        await expectLater(
          host.patchSettings(
            id,
            manifest,
            expectedRevision: saved.revision,
            changes: const [SetPluginSetting('flag', 'bad'), ReplacePluginSecret('token', 'x')],
          ),
          throwsA(isA<PluginSettingsInvalid>()),
        );
        expect(keys.reads, reads, reason: 'Earlier invalid intent precedes later key access.');
        await expectLater(
          host.patchSettings(
            id,
            manifest,
            expectedRevision: saved.revision,
            changes: const [ReplacePluginSecret('token', 'x'), SetPluginSetting('flag', 'bad')],
          ),
          throwsA(isA<PluginKeyUnavailable>()),
        );
        expect(
          keys.reads,
          reads + 1,
          reason: 'Earlier secret intent retains key-error precedence.',
        );
        keys.unavailable = false;
        final defaulted = await host.patchSettings(
          id,
          manifest,
          expectedRevision: saved.revision,
          changes: const [
            RemovePluginSetting('flag'),
            RemovePluginSetting('name'),
            RemovePluginSetting('mode'),
            RemovePluginSetting('tags'),
          ],
        );
        expect(defaulted.overrideIds, {'count'});
        expect(defaulted.values['flag'], false);
        expect(defaulted.values['name'], 'fallback');
        expect(defaulted.values['mode'], 'red');
        expect(defaulted.values['tags'], <String>[]);
        for (final definition in manifest.settings.where(
          (item) => ['name', 'mode', 'tags'].contains(item.id),
        )) {
          expect(PluginSettingsView.resetValue(definition), defaulted.values[definition.id]);
        }
        final requiredWithoutDefault = _manifest([
          _setting('name', 'text', required: true),
          _setting('token', 'secret', required: true),
        ]);
        final requiredArtifact = await _artifact(requiredWithoutDefault);
        host.bindings.bind(requiredArtifact, requiredWithoutDefault, id, platform: 'windows');
        expect(await host.prepare(requiredArtifact, null), isNull);
        final migrated = await host.readSettings(id, requiredWithoutDefault);
        expect(migrated.migratedIds, {
          'count',
        }, reason: 'Provider admission must not consume UI feedback.');
        await expectLater(
          host.patchSettings(
            id,
            requiredWithoutDefault,
            expectedRevision: migrated.revision,
            changes: const [],
          ),
          throwsA(isA<PluginSettingsInvalid>()),
        );
        final configured = await host.patchSettings(
          id,
          requiredWithoutDefault,
          expectedRevision: migrated.revision,
          changes: const [SetPluginSetting('name', '')],
        );
        expect(configured.values['name'], '');
        expect(await host.prepare(requiredArtifact, null), isNotNull);
        final retyped = _manifest([
          _setting('name', 'secret', required: true),
          _setting('token', 'text', defaultValue: 'public-default'),
        ]);
        final readsBeforeRetype = keys.reads;
        final reconciled = await host.readSettings(id, retyped);
        expect(reconciled.revision, configured.revision + 1);
        expect(reconciled.overrideIds, {'token'});
        expect((await host.readSettings(id, retyped)).overrideIds, {'token'});
        expect(reconciled.migratedIds, {
          'count',
          'name',
          'token',
        }, reason: 'Earlier unacknowledged reconciliation remains visible with later changes.');
        expect(reconciled.secretsPresent, isEmpty);
        expect(reconciled.values, {
          'token': 'public-default',
        }, reason: 'Ordinary text must not become a secret, nor ciphertext ordinary text.');
        expect(
          keys.reads,
          readsBeforeRetype,
          reason: 'Retyping away from ciphertext requires admission, not a key read.',
        );
        final retypedArtifact = await _artifact(retyped);
        host.bindings.bind(retypedArtifact, retyped, id, platform: 'windows');
        expect(await host.prepare(retypedArtifact, null), isNull);
        await host.patchSettings(
          id,
          retyped,
          expectedRevision: reconciled.revision,
          changes: const [ReplacePluginSecret('name', 'replacement')],
        );
        final retypedSnapshot = (await host.prepare(retypedArtifact, null))!.snapshot;
        expect(retypedSnapshot.settings['name']!.value, 'replacement');
        expect(retypedSnapshot.settings['token']!.value, 'public-default');
      } finally {
        keys.release();
        await host.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'native admitted sessions retain settings, locale and installation across pending rebind',
    () async {
      final directory = await Directory.systemTemp.createTemp('session-rebind-');
      final keys = _ControlledKeys();
      var locale = LocaleTag.tryParse('en')!;
      final host = PluginHostPersistence(
        directory: directory,
        secureStorage: keys,
        currentLocale: () => locale,
      );
      try {
        final manifest = _manifest([
          _setting('name', 'text'),
          _setting('token', 'secret', required: true),
        ]);
        final artifact = await _artifact(manifest);
        final oldId = host.newInstallationId();
        final newId = host.newInstallationId();
        for (final id in [oldId, newId]) {
          final initial = await host.readSettings(id, manifest);
          await host.patchSettings(
            id,
            manifest,
            expectedRevision: initial.revision,
            changes: [SetPluginSetting('name', id), ReplacePluginSecret('token', 'secret-$id')],
          );
        }
        host.bindings.bind(artifact, manifest, oldId, platform: 'windows');
        keys.pauseRead = true;
        final preparing = host.prepare(artifact, null);
        await keys.readStarted.future.timeout(_deadline);
        locale = LocaleTag.tryParse('ru')!;
        host.bindings.bind(artifact, manifest, newId, platform: 'android');
        keys.release();
        final oldSession = (await preparing.timeout(_deadline))!;
        final newSession = (await host.prepare(artifact, null))!;
        expect(oldSession.snapshot.settings['name']!.value, oldId);
        expect(oldSession.snapshot.locale.value, 'en');
        expect(oldSession.snapshot.platform, 'windows');
        expect(newSession.snapshot.settings['name']!.value, newId);
        expect(newSession.snapshot.locale.value, 'ru');
        expect(newSession.snapshot.platform, 'android');
        final oldView = await host.readSettings(oldId, manifest);
        await host.patchSettings(
          oldId,
          manifest,
          expectedRevision: oldView.revision,
          changes: const [SetPluginSetting('name', 'changed')],
        );
        expect(oldSession.snapshot.settings['name']!.value, oldId);
        await oldSession.call(PluginStorageCommand.set('owner', 'old'), null);
        await newSession.call(PluginStorageCommand.set('owner', 'new'), null);
        expect(
          await host.storage(oldId, PluginStorageCommand.get('owner'), null),
          isA<PluginStorageSuccess>().having((outcome) => outcome.value, 'owner', 'old'),
        );
        expect(
          await host.storage(newId, PluginStorageCommand.get('owner'), null),
          isA<PluginStorageSuccess>().having((outcome) => outcome.value, 'owner', 'new'),
        );
        final log = PluginHostLog.fromNative({
          'level': 'info',
          'message': 'admitted',
          'details': null,
        })!;
        expect(oldSession.log(log, 'old-invocation', 1), isTrue);
        expect(newSession.log(log, 'new-invocation', 2), isTrue);
        expect(host.readLogs(oldId).entries.single.invocationId, 'old-invocation');
        expect(host.readLogs(newId).entries.single.invocationId, 'new-invocation');
        oldSession.capture('source.invalid', 'diagnostic-invocation', 7);
        final diagnostic = host.readLogs(oldId).entries.last;
        expect(diagnostic.level, 'error');
        expect(diagnostic.message, 'source.invalid');
        expect(diagnostic.pluginId, manifest.id.value);
        expect(diagnostic.version, manifest.version.value);
        expect(diagnostic.invocationId, 'diagnostic-invocation');
        expect(diagnostic.callId, 7);
        oldSession.capture('é' * 1025, 'rejected-diagnostic');
        expect(host.readLogs(oldId).entries, hasLength(2));
        expect(host.readLogs(oldId).droppedCount, 1);
        await host.dispose();
        expect(oldSession.snapshot.settings['name']!.value, oldId);
        expect(oldSession.log(log, 'late', 3), isFalse);
        oldSession
          ..capture('late-diagnostic', 'late', 4)
          ..capture('é' * 1025, 'rejected-late-diagnostic');
        expect(host.readLogs(oldId).droppedCount, 0);
        expect(host.readLogs(oldId).entries, isEmpty);
        expect(await host.prepare(artifact, null), isNull);
        await expectLater(
          oldSession.call(PluginStorageCommand.get('owner'), null),
          throwsStateError,
        );
      } finally {
        keys.release();
        await host.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  test('vault ciphertext is immutable and authenticated to installation and setting', () async {
    final directory = await Directory.systemTemp.createTemp('vault-ciphertext-');
    final keys = _ControlledKeys();
    final vault = DeviceSecretVault(directory, () async {}, keys);
    try {
      await vault.admit(() async {
        final sealed = await vault.seal('installation', 'setting', 'plaintext');
        expect(() => sealed.bytes[0] = 0, throwsUnsupportedError);
        expect(await vault.unseal('installation', 'setting', sealed.bytes), 'plaintext');
        await expectLater(
          vault.unseal('other-installation', 'setting', sealed.bytes),
          throwsA(isA<PluginKeyUnavailable>()),
        );
        await expectLater(
          vault.unseal('installation', 'other-setting', sealed.bytes),
          throwsA(isA<PluginKeyUnavailable>()),
        );
      });
    } finally {
      await vault.dispose();
      await directory.delete(recursive: true);
    }
  });
}

Map<String, Object?> _setting(
  String id,
  String type, {
  bool required = false,
  Object? defaultValue,
  List<String>? options,
}) => {
  'id': id,
  'type': type,
  'label': {'en': id},
  'required': required,
  'defaultValue': ?defaultValue,
  if (options != null)
    'options': [
      for (final option in options)
        {
          'value': option,
          'label': {'en': option},
        },
    ],
};

final _manifestSources = Expando<String>();

PluginManifest _manifest(List<Map<String, Object?>> settings) {
  final source = jsonEncode({
    'manifestVersion': 1,
    'id': 'dev.example.vault-settings',
    'name': 'Vault settings',
    'version': '1.0.0',
    'pluginApiVersion': '>=1.0.0 <2.0.0',
    'entry': 'index.dart',
    'settings': settings,
  });
  final manifest = const PluginManifestParser().parse(source).manifest!;
  _manifestSources[manifest] = source;
  return manifest;
}

Future<PluginExecutableArtifact> _artifact(PluginManifest manifest) async {
  final catalog = PluginProfileCatalog(
    apiAdapter: const D4rtPluginApiV1Profile(),
    runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
  );
  final inspection =
      await PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        catalog: catalog,
      ).inspect(
        MemoryPluginPackageReader(
          files: {
            pluginManifestPath: utf8.encode(_manifestSources[manifest]!),
            'index.dart': utf8.encode('''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async =>
      SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      throw const SourceNotFoundException();
}
'''),
          },
        ),
      );
  expect(
    inspection,
    isA<ValidPluginPackage>(),
    reason: inspection.diagnostics.map((d) => '${d.code}: ${d.message}').join(', '),
  );
  return (inspection as ValidPluginPackage).artifact;
}

final class _SettingsQueries extends QueryInterceptor {
  bool observe = false;
  int ciphertextDeletes = 0;
  final secretDiscovery = Completer<void>();

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runSelect(statement, args);
    if (observe && statement.contains('plugin_secrets') && !secretDiscovery.isCompleted) {
      secretDiscovery.complete();
    }
    return rows;
  }

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) {
    if (observe && statement.contains('plugin_secrets')) ciphertextDeletes++;
    return executor.runDelete(statement, args);
  }
}

final class _ControlledKeys extends FlutterSecureStorage {
  String? value;
  bool unavailable = false;
  bool pauseRead = false;
  int reads = 0;
  final readStarted = Completer<void>();
  final _released = Completer<void>();

  void release() {
    if (!_released.isCompleted) _released.complete();
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    reads++;
    if (pauseRead) {
      pauseRead = false;
      readStarted.complete();
      await _released.future;
    }
    if (unavailable) throw StateError('OS key service unavailable');
    return value;
  }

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
    if (unavailable) throw StateError('OS key service unavailable');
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
    if (unavailable) throw StateError('OS key service unavailable');
    value = null;
  }
}
