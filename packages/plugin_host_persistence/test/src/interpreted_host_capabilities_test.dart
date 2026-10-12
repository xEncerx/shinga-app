import 'dart:async';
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
    'interpreted settings and bound sessions survive host changes without mutable aliases',
    () async {
      final dir = await Directory.systemTemp.createTemp('interpreted-host-m5-');
      var effectiveLocale = LocaleTag.tryParse('en-US')!;
      final keys = _MemoryKeys();
      final snapshotBarrier = _HostBarrier();
      final prepareBarrier = _HostBarrier();
      final disposalBarrier = _HostBarrier();
      final rebindBarrier = _HostBarrier();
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
      final beforeTags = await context.settings.get<List<String>>('tags');
      await context.storage.get('snapshot-barrier');
      final after = await context.settings.get<String>('name');
      final afterTags = await context.settings.get<List<String>>('tags');
      await context.storage.set('snapshot-value', after);
      context.logger.info('snapshot-$after');
      return SourceSearchResult(items: const [], nextContinuation: {
        'before': before, 'after': after, 'beforeTags': beforeTags, 'afterTags': afterTags,
        'locale': context.runtimeInfo.locale.value,
        'platform': context.runtimeInfo.platform,
        'capabilities': context.runtimeInfo.capabilities.toList(),
      });
    }
    if (request.query == 'types') {
      return SourceSearchResult(items: const [], nextContinuation: {
        'text': await context.settings.get<String>('name'),
        'secret': await context.settings.get<String>('token'),
        'flag': await context.settings.get<bool>('flag'),
        'count': await context.settings.get<num>('count'),
        'mode': await context.settings.get<String>('mode'),
        'tags': await context.settings.get<List<String>>('tags'),
        'optionalText': await context.settings.get<String>('optional'),
        'optionalSecret': await context.settings.get<String>('optional-token'),
        'optionalNum': await context.settings.get<num>('optional-count'),
        'optionalSelect': await context.settings.get<String>('optional-mode'),
        'optionalList': await context.settings.get<List<String>>('optional-tags'),
        'unknownString': await _error(context.settings.get<String>('unknown')),
        'unknownBool': await _error(context.settings.get<bool>('unknown')),
        'unknownNum': await _error(context.settings.get<num>('unknown')),
        'unknownList': await _error(context.settings.get<List<String>>('unknown')),
        'unknownUnsupported': await _error(context.settings.get<int>('unknown')),
        'wrongString': await _error(context.settings.get<String>('flag')),
        'wrongBool': await _error(context.settings.get<bool>('name')),
        'wrongNum': await _error(context.settings.get<num>('tags')),
        'wrongList': await _error(context.settings.get<List<String>>('count')),
        'unsetWrongString': await _error(context.settings.get<String>('optional-count')),
        'unsetWrongBool': await _error(context.settings.get<bool>('optional')),
        'unsetWrongNum': await _error(context.settings.get<num>('optional-tags')),
        'unsetWrongList': await _error(context.settings.get<List<String>>('optional-mode')),
        'unsupportedInt': await _error(context.settings.get<int>('count')),
        'unsupportedDouble': await _error(context.settings.get<double>('count')),
        'unsupportedObject': await _error(context.settings.get<Object>('name')),
        'unsupportedList': await _error(context.settings.get<List<Object>>('tags')),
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
  Future<String> _error(Future<Object?> value) async {
    try {
      await value;
      return 'not-thrown';
    } on SourceSettingsException catch (error) {
      return error.code;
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
            {
              'id': 'flag',
              'type': 'boolean',
              'label': {'en': 'Flag'},
              'defaultValue': false,
            },
            {
              'id': 'count',
              'type': 'num',
              'label': {'en': 'Count'},
              'defaultValue': 1.5,
            },
            {
              'id': 'mode',
              'type': 'select',
              'label': {'en': 'Mode'},
              'options': [
                {
                  'value': 'blue',
                  'label': {'en': 'Blue'},
                },
              ],
              'defaultValue': 'blue',
            },
            {
              'id': 'optional-token',
              'type': 'secret',
              'label': {'en': 'Optional token'},
            },
            {
              'id': 'optional-count',
              'type': 'num',
              'label': {'en': 'Optional count'},
            },
            {
              'id': 'optional-mode',
              'type': 'select',
              'label': {'en': 'Optional mode'},
              'options': [
                {
                  'value': 'blue',
                  'label': {'en': 'Blue'},
                },
              ],
            },
            {
              'id': 'optional-tags',
              'type': 'multiSelect',
              'label': {'en': 'Optional tags'},
              'options': [
                {
                  'value': 'blue',
                  'label': {'en': 'Blue'},
                },
              ],
            },
          ],
        });
        final api = PluginApiRegistry(
          adapters: const [D4rtPluginApiV1Profile()],
        );
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
        final inspector = PluginPackageInspector(
          manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
          catalog: catalog,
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
        host.bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        final observed = _DispatchCountingHost(host);
        final executor = PluginRuntimeExecutor(
          catalog: catalog,
          scheduler: PluginInvocationScheduler(),
          hostCapabilities: observed,
          currentLocale: () => effectiveLocale,
        );
        Future<PluginInvocationResponse> invoke(String id, {String? query}) => executor.invoke(
          artifact: valid.artifact,
          invocationId: id,
          method: 'search',
          params: {
            'query': ?query,
            'values': <String, Object?>{},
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
        expect((await invoke('generic-types', query: 'types')).result, {
          'items': <Object?>[],
          'nextContinuation': {
            'text': 'author',
            'secret': 'sensitive-marker',
            'flag': false,
            'count': 1.5,
            'mode': 'blue',
            'tags': <String>[],
            'optionalText': null,
            'optionalSecret': null,
            'optionalNum': null,
            'optionalSelect': 'blue',
            'optionalList': <String>[],
            'unknownString': 'settings.unknown_id',
            'unknownBool': 'settings.unknown_id',
            'unknownNum': 'settings.unknown_id',
            'unknownList': 'settings.unknown_id',
            'unknownUnsupported': 'settings.unknown_id',
            'wrongString': 'settings.invalid_type',
            'wrongBool': 'settings.invalid_type',
            'wrongNum': 'settings.invalid_type',
            'wrongList': 'settings.invalid_type',
            'unsetWrongString': 'settings.invalid_type',
            'unsetWrongBool': 'settings.invalid_type',
            'unsetWrongNum': 'settings.invalid_type',
            'unsetWrongList': 'settings.invalid_type',
            'unsupportedInt': 'settings.invalid_type',
            'unsupportedDouble': 'settings.invalid_type',
            'unsupportedObject': 'settings.invalid_type',
            'unsupportedList': 'settings.invalid_type',
          },
        });
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('first'),
            null,
          ),
          _success({'name': 'author', 'nested': null}),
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
        observed.readBarrier = snapshotBarrier;
        final oldInvocation = invoke('snapshot-old', query: 'snapshot');
        await snapshotBarrier.started.future.timeout(const Duration(seconds: 5));
        observed.readBarrier = null;
        effectiveLocale = LocaleTag.tryParse('de-DE')!;
        final view = await host.readSettings(installation, valid.manifest);
        await host.patchSettings(
          installation,
          valid.manifest,
          expectedRevision: view.revision,
          changes: const [
            SetPluginSetting('name', 'revised'),
            SetPluginSetting('tags', ['blue']),
          ],
        );
        snapshotBarrier.release();
        expect((await oldInvocation).result, {
          'items': <Object?>[],
          'nextContinuation': {
            'before': 'author',
            'after': 'author',
            'beforeTags': <String>[],
            'afterTags': <String>[],
            'locale': 'ru-RU',
            'platform': 'windows',
            'capabilities': ['settings.read', 'storage', 'http', 'logger', 'runtime.info'],
          },
        });
        expect((await invoke('snapshot-new', query: 'snapshot')).result, {
          'items': <Object?>[],
          'nextContinuation': {
            'before': 'revised',
            'after': 'revised',
            'beforeTags': ['blue'],
            'afterTags': ['blue'],
            'locale': 'de-DE',
            'platform': 'windows',
            'capabilities': ['settings.read', 'storage', 'http', 'logger', 'runtime.info'],
          },
        });
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.has('key-0'),
            null,
          ),
          _success(false),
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
            PluginStorageCommand.get('first'),
            null,
          ),
          _success({'name': 'author', 'nested': null}),
        );
        // A new coordinator must read durable ordinary values, ciphertext and
        // storage through the inspected-artifact -> executor -> worker route.
        await host.dispose();
        host = PluginHostPersistence(
          directory: dir,
          secureStorage: keys,
          currentLocale: () => effectiveLocale,
        )..bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('first'),
            null,
          ),
          _success({'name': 'author', 'nested': null}),
        );
        final reopenedExecutor = PluginRuntimeExecutor(
          catalog: catalog,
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
            'values': <String, Object?>{},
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
        // Preparation binds identity and locale before its asynchronous key read.
        final nextInspection = await inspector.inspect(
          MemoryPluginPackageReader(
            files: {
              pluginManifestPath: utf8.encode(manifestJson.replaceFirst('"1.0.0"', '"2.0.0"')),
              'index.dart': utf8.encode(source),
            },
          ),
        );
        expect(nextInspection, isA<ValidPluginPackage>());
        final next = nextInspection as ValidPluginPackage;
        final nextInstallation = host.newInstallationId();
        final nextInitial = await host.readSettings(nextInstallation, next.manifest);
        await host.patchSettings(
          nextInstallation,
          next.manifest,
          expectedRevision: nextInitial.revision,
          changes: const [
            SetPluginSetting('name', 'next-owner'),
            ReplacePluginSecret('token', 'next-secret'),
            SetPluginSetting('tags', ['red']),
          ],
        );
        effectiveLocale = LocaleTag.tryParse('en-US')!;
        keys.readBarrier = prepareBarrier;
        final preparingOld = host.prepare(valid.artifact, null);
        await prepareBarrier.started.future.timeout(const Duration(seconds: 5));
        effectiveLocale = LocaleTag.tryParse('fr-FR')!;
        host.bindings.bind(next.artifact, next.manifest, nextInstallation, platform: 'android');
        prepareBarrier.release();
        final oldSession = (await preparingOld)!;
        final nextSession = (await host.prepare(next.artifact, null))!;
        expect(await host.prepare(valid.artifact, null), isNull);
        expect(oldSession.snapshot.locale.value, 'en-US');
        expect(oldSession.snapshot.platform, 'windows');
        expect(oldSession.snapshot.settings['name']!.value, 'revised');
        expect(oldSession.snapshot.settings['token']!.value, 'sensitive-marker');
        expect(oldSession.snapshot.settings['tags']!.value, ['blue']);
        expect(nextSession.snapshot.locale.value, 'fr-FR');
        expect(nextSession.snapshot.platform, 'android');
        expect(nextSession.snapshot.settings['name']!.value, 'next-owner');
        expect(nextSession.snapshot.settings['token']!.value, 'next-secret');
        expect(nextSession.snapshot.settings['tags']!.value, ['red']);
        // Exercise the same captured descriptor through the real worker after
        // rebinding, rather than only checking the session's field values.
        host.bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        effectiveLocale = LocaleTag.tryParse('es-ES')!;
        final reboundHost = _DispatchCountingHost(host)..readBarrier = rebindBarrier;
        final reboundExecutor = PluginRuntimeExecutor(
          catalog: catalog,
          scheduler: PluginInvocationScheduler(),
          hostCapabilities: reboundHost,
          currentLocale: () => effectiveLocale,
        );
        Future<PluginInvocationResponse> invokeBound(
          PluginExecutableArtifact artifact,
          String id,
        ) => reboundExecutor.invoke(
          artifact: artifact,
          invocationId: id,
          method: 'search',
          params: {'query': 'snapshot', 'values': <String, Object?>{}},
          limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 8)),
        );
        final runningOld = invokeBound(valid.artifact, 'rebind-old');
        await rebindBarrier.started.future.timeout(const Duration(seconds: 5));
        reboundHost.readBarrier = null;
        effectiveLocale = LocaleTag.tryParse('ja-JP')!;
        host.bindings.bind(next.artifact, next.manifest, nextInstallation, platform: 'android');
        final runningNew = invokeBound(next.artifact, 'rebind-new');
        rebindBarrier.release();
        expect((await runningOld).result, {
          'items': <Object?>[],
          'nextContinuation': {
            'before': 'revised',
            'after': 'revised',
            'beforeTags': ['blue'],
            'afterTags': ['blue'],
            'locale': 'es-ES',
            'platform': 'windows',
            'capabilities': ['settings.read', 'storage', 'http', 'logger', 'runtime.info'],
          },
        });
        expect((await runningNew).result, {
          'items': <Object?>[],
          'nextContinuation': {
            'before': 'next-owner',
            'after': 'next-owner',
            'beforeTags': ['red'],
            'afterTags': ['red'],
            'locale': 'ja-JP',
            'platform': 'android',
            'capabilities': ['settings.read', 'storage', 'http', 'logger', 'runtime.info'],
          },
        });
        expect(
          await host.storage(installation, PluginStorageCommand.get('snapshot-value'), null),
          _success('revised'),
        );
        expect(
          await host.storage(nextInstallation, PluginStorageCommand.get('snapshot-value'), null),
          _success('next-owner'),
        );
        expect(
          host
              .readLogs(installation)
              .entries
              .singleWhere((entry) => entry.invocationId == 'rebind-old')
              .version,
          '1.0.0',
        );
        expect(
          host
              .readLogs(nextInstallation)
              .entries
              .singleWhere((entry) => entry.invocationId == 'rebind-new')
              .version,
          '2.0.0',
        );
        expect(
          await oldSession.call(PluginStorageCommand.set('session-owner', 'old'), null),
          _success(null),
        );
        expect(
          await nextSession.call(PluginStorageCommand.set('session-owner', 'new'), null),
          _success(null),
        );
        final diagnostic = PluginHostLog.fromNative({
          'level': 'info',
          'message': 'bound-owner',
          'details': null,
        })!;
        expect(oldSession.log(diagnostic, 'old-session', 41), isTrue);
        expect(nextSession.log(diagnostic, 'new-session', 42), isTrue);
        oldSession
          ..capture('old-capture', 'old-session', 43)
          ..dropLogs(2);
        nextSession.dropLogs(3);
        final oldLog = host
            .readLogs(installation)
            .entries
            .singleWhere((entry) => entry.message == 'bound-owner');
        final newLog = host
            .readLogs(nextInstallation)
            .entries
            .singleWhere((entry) => entry.message == 'bound-owner');
        expect(
          (oldLog.pluginId, oldLog.version, oldLog.invocationId, oldLog.callId),
          ('dev.shinga.host-fixture', '1.0.0', 'old-session', 41),
        );
        expect(
          (newLog.pluginId, newLog.version, newLog.invocationId, newLog.callId),
          ('dev.shinga.host-fixture', '2.0.0', 'new-session', 42),
        );
        expect(host.readLogs(installation).droppedCount, 2);
        expect(host.readLogs(nextInstallation).droppedCount, 3);
        expect(
          await host.storage(installation, PluginStorageCommand.get('session-owner'), null),
          _success('old'),
        );
        expect(
          await host.storage(nextInstallation, PluginStorageCommand.get('session-owner'), null),
          _success('new'),
        );
        // Already admitted preparation drains; retained sessions never reopen
        // storage or recreate diagnostics after the host has disposed.
        keys.readBarrier = disposalBarrier;
        final preparingAtDisposal = host.prepare(next.artifact, null);
        await disposalBarrier.started.future.timeout(const Duration(seconds: 5));
        final disposing = host.dispose();
        expect(await host.prepare(next.artifact, null), isNull);
        disposalBarrier.release();
        final disposedSession = (await preparingAtDisposal)!;
        await disposing;
        expect(disposedSession.snapshot.settings['name']!.value, 'next-owner');
        expect(oldSession.snapshot.locale.value, 'en-US');
        expect(nextSession.snapshot.locale.value, 'fr-FR');
        for (final session in [oldSession, nextSession, disposedSession]) {
          await expectLater(
            session.call(PluginStorageCommand.get('session-owner'), null),
            throwsStateError,
          );
          expect(session.log(diagnostic, 'after-disposal', 44), isFalse);
          session
            ..capture('after-disposal', 'after-disposal')
            ..dropLogs(1);
        }
        for (final id in [installation, nextInstallation]) {
          expect(host.readLogs(id).entries, isEmpty);
          expect(host.readLogs(id).droppedCount, 0);
        }
      } finally {
        snapshotBarrier.release();
        prepareBarrier.release();
        disposalBarrier.release();
        rebindBarrier.release();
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
      );
      final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
      final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
      final inspector = PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        catalog: catalog,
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
        host.bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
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
        catalog: catalog,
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
              'values': <String, Object?>{},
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
            PluginStorageCommand.get('owner'),
            null,
          ),
          _success({'name': name}),
        );
      }
      await _requirePhysicalRelease(scheduler);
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
        );
        final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
        final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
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
        host.bindings.bind(valid.artifact, valid.manifest, installation, platform: 'windows');
        await host.storage(
          installation,
          PluginStorageCommand.set('protected', 'unchanged'),
          null,
        );
        final observed = _DispatchCountingHost(host);
        final scheduler = PluginInvocationScheduler();
        final response =
            await PluginRuntimeExecutor(
              catalog: catalog,
              scheduler: scheduler,
              hostCapabilities: observed,
              currentLocale: () => LocaleTag.tryParse('en')!,
            ).invoke(
              artifact: valid.artifact,
              invocationId: 'native-spoof',
              method: 'search',
              params: {
                'values': <String, Object?>{},
              },
              limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 8)),
            );

        expect(response.error?.category, PluginErrorCategory.protocolViolation);
        expect(response.error?.code, 'host_call.protocol_invalid');
        expect(observed.storageCalls, 0);
        expect(
          await host.storage(
            installation,
            PluginStorageCommand.get('protected'),
            null,
          ),
          _success('unchanged'),
        );
        await _requirePhysicalRelease(scheduler);
        expect(scheduler.active, 0);
      } finally {
        await host.dispose();
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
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

final class _DispatchCountingHost implements PluginHostCapabilities {
  _DispatchCountingHost(this.host);

  final PluginHostPersistence host;
  int storageCalls = 0;
  _HostBarrier? readBarrier;

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) async {
    final session = await host.prepare(artifact, cancellationToken);
    return session == null ? null : _DispatchCountingSession(this, session, readBarrier);
  }
}

final class _DispatchCountingSession implements PluginHostSession {
  const _DispatchCountingSession(this.owner, this.delegate, this.readBarrier);

  final _DispatchCountingHost owner;
  final PluginHostSession delegate;
  final _HostBarrier? readBarrier;

  @override
  PluginHostSnapshot get snapshot => delegate.snapshot;

  @override
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) async {
    owner.storageCalls++;
    if (command case PluginStorageRead(:final key) when key == 'snapshot-barrier') {
      await readBarrier?.wait();
    }
    return await delegate.call(command, cancellationToken);
  }

  @override
  Future<PluginHttpOutcome> http(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) => delegate.http(command, cancellationToken);

  @override
  bool log(PluginHostLog entry, String invocationId, int callId) =>
      delegate.log(entry, invocationId, callId);

  @override
  void dropLogs(int count) => delegate.dropLogs(count);

  @override
  void capture(String code, String invocationId, [int? callId]) =>
      delegate.capture(code, invocationId, callId);
}

final class _HostBarrier {
  final started = Completer<void>();
  final _released = Completer<void>();

  Future<void> wait() {
    if (!started.isCompleted) started.complete();
    return _released.future;
  }

  void release() {
    if (!_released.isCompleted) _released.complete();
  }
}

final class _MemoryKeys extends FlutterSecureStorage {
  String? value;
  _HostBarrier? readBarrier;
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
    final barrier = readBarrier;
    readBarrier = null;
    await barrier?.wait();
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

Matcher _success(Object? value) =>
    isA<PluginStorageSuccess>().having((outcome) => outcome.value, 'value', value);
