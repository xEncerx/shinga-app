import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_host_persistence/src/plugin_log_store.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late _TestKeyStore secure;
  late PluginHostPersistence host;
  late PluginManifest manifest;
  late String first;
  late String second;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('plugin-host-m5-');
    secure = _TestKeyStore();
    host = PluginHostPersistence(
      directory: directory,
      secureStorage: secure,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );
    first = host.newInstallationId();
    second = host.newInstallationId();
    manifest = const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.example.persistence',
            'name': 'Persistence fixture',
            'version': '1.0.0',
            'pluginApiVersion': '>=1.0.0 <2.0.0',
            'entry': 'index.dart',
            'settings': [
              {
                'id': 'name',
                'type': 'text',
                'label': {'en': 'Name'},
                'defaultValue': 'default',
              },
              {
                'id': 'token',
                'type': 'secret',
                'label': {'en': 'Token'},
                'required': true,
              },
              {
                'id': 'flag',
                'type': 'boolean',
                'label': {'en': 'Flag'},
                'defaultValue': false,
              },
            ],
          }),
        )
        .manifest!;
  });

  tearDown(() async {
    await host.dispose();
    await directory.delete(recursive: true);
  });

  test('unconfirmed recovery fails asynchronously without touching key or durable state', () async {
    final pending = host.recoverLostKey(confirmed: false);
    await expectLater(pending, throwsArgumentError);
    expect(secure.reads, 0);
    expect(secure.value, isNull);
    expect(await directory.list().toList(), isEmpty);
  });

  test(
    'partial settings revision, secret ciphertext, and lost-key recovery preserve ordinary state',
    () async {
      final empty = await host.readSettings(first, manifest);
      expect(empty.values, {'name': 'default', 'flag': false});
      final saved = await host.patchSettings(
        first,
        manifest,
        expectedRevision: empty.revision,
        changes: const [
          SetPluginSetting('name', 'author'),
          ReplacePluginSecret('token', 'secret-value'),
        ],
      );
      expect(saved.secretsPresent, {'token'});
      expect(saved.values['name'], 'author');
      expect(
        await host.storage(
          first,
          PluginStorageCommand.set('counter', {'n': 1}),
          null,
        ),
        _success(null),
      );
      await host.patchSettings(
        first,
        manifest,
        expectedRevision: saved.revision,
        changes: const [SetPluginSetting('flag', true)],
      );
      await expectLater(
        host.patchSettings(
          first,
          manifest,
          expectedRevision: saved.revision,
          changes: const [RemovePluginSetting('name')],
        ),
        throwsA(isA<PluginSettingsConflict>()),
      );
      expect(
        await host.readSettings(first, manifest),
        isA<PluginSettingsView>().having((v) => v.secretsPresent, 'retained secret', {'token'}),
      );
      final dbs = await directory.list().where((f) => f.path.endsWith('.sqlite')).toList();
      expect(dbs, hasLength(1));
      final bytes = await (dbs.single as File).readAsBytes();
      expect(utf8.decode(bytes, allowMalformed: true), isNot(contains('secret-value')));

      await host.dispose();
      host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      expect((await host.readSettings(first, manifest)).values['name'], 'author');
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('counter'),
          null,
        ),
        _success({'n': 1}),
      );
      secure.value = null;
      await expectLater(
        host.patchSettings(
          first,
          manifest,
          expectedRevision: 2,
          changes: const [ReplacePluginSecret('token', 'other')],
        ),
        throwsA(isA<PluginKeyUnavailable>()),
      );
      secure.unavailable = true;
      await expectLater(host.recoverLostKey(confirmed: true), throwsA(isA<PluginKeyUnavailable>()));
      secure.unavailable = false;
      await host.recoverLostKey(confirmed: true);
      final recovered = await host.readSettings(first, manifest);
      expect(recovered.secretsPresent, isEmpty);
      expect(recovered.values['name'], 'author');
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('counter'),
          null,
        ),
        _success({'n': 1}),
      );
    },
  );

  test('one CAS contender wins and a failed mixed patch leaves durable state unchanged', () async {
    final initial = await host.readSettings(first, manifest);
    final configured = await host.patchSettings(
      first,
      manifest,
      expectedRevision: initial.revision,
      changes: const [
        SetPluginSetting('name', 'before'),
        ReplacePluginSecret('token', 'original-secret'),
      ],
    );
    final inspectionDb = PluginDatabase(File('${directory.path}/plugin_$first.sqlite'));
    late List<int> originalCiphertext;
    try {
      originalCiphertext = List<int>.of(
        (await inspectionDb.select(inspectionDb.pluginSecrets).getSingle()).sealed,
      );
    } finally {
      await inspectionDb.close();
    }
    Future<bool> contend(String name) async {
      try {
        await host.patchSettings(
          first,
          manifest,
          expectedRevision: configured.revision,
          changes: [SetPluginSetting('name', name)],
        );
        return true;
      } on PluginSettingsConflict {
        return false;
      }
    }

    expect(await Future.wait([contend('winner'), contend('loser')]), [true, false]);
    final won = await host.readSettings(first, manifest);
    expect(won.values, {'name': 'winner', 'flag': false});
    expect(won.revision, configured.revision + 1);
    await expectLater(
      host.patchSettings(
        first,
        manifest,
        expectedRevision: won.revision,
        changes: const [
          SetPluginSetting('name', 'must-not-persist'),
          ReplacePluginSecret('token', 'must-not-replace'),
          SetPluginSetting('flag', 'wrong-type'),
        ],
      ),
      throwsA(isA<PluginSettingsInvalid>()),
    );
    await host.dispose();
    final reopenedDb = PluginDatabase(File('${directory.path}/plugin_$first.sqlite'));
    try {
      expect(
        (await reopenedDb.select(reopenedDb.pluginSecrets).getSingle()).sealed,
        orderedEquals(originalCiphertext),
        reason: 'An invalid mixed patch must retain the original secret, not just its ID.',
      );
    } finally {
      await reopenedDb.close();
    }
    host = PluginHostPersistence(
      directory: directory,
      secureStorage: secure,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );
    final reopened = await host.readSettings(first, manifest);
    expect(reopened.values, {'name': 'winner', 'flag': false});
    expect(reopened.secretsPresent, {'token'});
    expect(reopened.revision, won.revision);
    expect((await host.readSettings(second, manifest)).values, {'name': 'default', 'flag': false});
    expect((await host.readSettings(second, manifest)).secretsPresent, isEmpty);
    // A successful empty patch still advances the baseline CAS revision.
    final empty = await host.patchSettings(
      first,
      manifest,
      expectedRevision: reopened.revision,
      changes: const [],
    );
    expect(empty.revision, reopened.revision + 1);
    expect(empty.values, reopened.values);
  });

  test(
    'manifest migration retains valid selections and reports only changed saved values',
    () async {
      final oldData = <String, Object?>{
        'manifestVersion': 1,
        'id': 'dev.example.migrate',
        'name': 'Migration fixture',
        'version': '1.0.0',
        'pluginApiVersion': '>=1.0.0 <2.0.0',
        'entry': 'index.dart',
        'settings': [
          {
            'id': 'mode',
            'type': 'select',
            'label': {'en': 'Mode'},
            'options': [
              {
                'value': 'alpha',
                'label': {'en': 'Alpha'},
              },
              {
                'value': 'beta',
                'label': {'en': 'Beta'},
              },
            ],
            'defaultValue': 'alpha',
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
          },
          {
            'id': 'note',
            'type': 'text',
            'label': {'en': 'Note'},
          },
        ],
      };
      const parser = PluginManifestParser();
      final oldManifest = parser.parse(jsonEncode(oldData)).manifest!;
      final initial = await host.readSettings(first, oldManifest);
      final saved = await host.patchSettings(
        first,
        oldManifest,
        expectedRevision: initial.revision,
        changes: const [
          SetPluginSetting('mode', 'beta'),
          SetPluginSetting('tags', ['red', 'blue']),
          SetPluginSetting('note', 'ordinary'),
        ],
      );
      final changedData = {
        ...oldData,
        'version': '2.0.0',
        'settings': [
          {
            'id': 'mode',
            'type': 'select',
            'label': {'en': 'Mode'},
            'options': [
              {
                'value': 'gamma',
                'label': {'en': 'Gamma'},
              },
              {
                'value': 'delta',
                'label': {'en': 'Delta'},
              },
            ],
          },
          {
            'id': 'tags',
            'type': 'multiSelect',
            'label': {'en': 'Tags'},
            'options': [
              {
                'value': 'blue',
                'label': {'en': 'Blue'},
              },
              {
                'value': 'green',
                'label': {'en': 'Green'},
              },
            ],
          },
          {
            'id': 'note',
            'type': 'boolean',
            'label': {'en': 'Note'},
            'defaultValue': false,
          },
          {
            'id': 'required',
            'type': 'text',
            'label': {'en': 'Required'},
            'required': true,
          },
        ],
      };
      final changed = parser.parse(jsonEncode(changedData)).manifest!;

      final migrated = await host.readSettings(first, changed);

      expect(migrated.values, {
        'mode': 'gamma',
        'tags': ['blue'],
        'note': false,
      });
      expect(migrated.migratedIds, {'mode', 'tags', 'note'});
      expect(migrated.revision, saved.revision + 1);
      final again = await host.readSettings(first, changed);
      expect(again.migratedIds, {'mode', 'tags', 'note'});
      expect(again.revision, migrated.revision);
      host.acknowledgeSettingsMigration(first, saved.revision);
      expect((await host.readSettings(first, changed)).migratedIds, {'mode', 'tags', 'note'});
      host.acknowledgeSettingsMigration(first, again.revision);
      expect((await host.readSettings(first, changed)).migratedIds, isEmpty);
    },
  );

  test('a stale patch preserves the preceding manifest migration across reopen', () async {
    PluginManifest selectionManifest(String option) => const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.example.cas-migration',
            'name': 'CAS migration',
            'version': '1.0.0',
            'pluginApiVersion': '>=1.0.0 <2.0.0',
            'entry': 'index.dart',
            'settings': [
              {
                'id': 'mode',
                'type': 'select',
                'label': {'en': 'Mode'},
                'options': [
                  {
                    'value': option,
                    'label': {'en': option},
                  },
                ],
              },
            ],
          }),
        )
        .manifest!;
    final old = selectionManifest('old');
    final initial = await host.readSettings(first, old);
    final saved = await host.patchSettings(
      first,
      old,
      expectedRevision: initial.revision,
      changes: const [SetPluginSetting('mode', 'old')],
    );
    final changed = selectionManifest('new');
    await expectLater(
      host.patchSettings(
        first,
        changed,
        expectedRevision: saved.revision,
        changes: const [SetPluginSetting('mode', 'new')],
      ),
      throwsA(isA<PluginSettingsConflict>()),
    );
    await host.dispose();
    host = PluginHostPersistence(
      directory: directory,
      secureStorage: secure,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );
    final migrated = await host.readSettings(first, changed);
    expect(migrated.values, {'mode': 'new'});
    expect(migrated.revision, saved.revision + 1);
    expect(migrated.migratedIds, isEmpty);
  });

  test('all-stale multiselect uses new default while explicit empty stays selected', () async {
    const ids = ['partial', 'defaulted', 'no-default', 'explicit-empty'];
    final oldData = {
      'manifestVersion': 1,
      'id': 'dev.example.selection-migration',
      'name': 'Selection migration',
      'version': '1.0.0',
      'pluginApiVersion': '>=1.0.0 <2.0.0',
      'entry': 'index.dart',
      'settings': [
        for (final id in ids)
          {
            'id': id,
            'type': 'multiSelect',
            'label': {'en': id},
            'options': [
              {
                'value': 'old',
                'label': {'en': 'Old'},
              },
              {
                'value': 'still',
                'label': {'en': 'Still'},
              },
            ],
          },
      ],
    };
    const parser = PluginManifestParser();
    final oldManifest = parser.parse(jsonEncode(oldData)).manifest!;
    final initial = await host.readSettings(first, oldManifest);
    final saved = await host.patchSettings(
      first,
      oldManifest,
      expectedRevision: initial.revision,
      changes: const [
        SetPluginSetting('partial', ['old', 'still']),
        SetPluginSetting('defaulted', ['old']),
        SetPluginSetting('no-default', ['old']),
        SetPluginSetting('explicit-empty', <String>[]),
      ],
    );
    final changed = parser
        .parse(
          jsonEncode({
            ...oldData,
            'version': '2.0.0',
            'settings': [
              for (final id in ids)
                {
                  'id': id,
                  'type': 'multiSelect',
                  'label': {'en': id},
                  'options': [
                    if (id == 'partial')
                      {
                        'value': 'still',
                        'label': {'en': 'Still'},
                      },
                    {
                      'value': 'new',
                      'label': {'en': 'New'},
                    },
                  ],
                  if (id != 'no-default') 'defaultValue': ['new'],
                },
            ],
          }),
        )
        .manifest!;

    final migrated = await host.readSettings(first, changed);
    expect(migrated.values, {
      'partial': ['still'],
      'defaulted': ['new'],
      'no-default': <String>[],
      'explicit-empty': <String>[],
    });
    expect(migrated.migratedIds, {'partial', 'defaulted', 'no-default'});
    expect(migrated.revision, saved.revision + 1);
    await host.dispose();
    host = PluginHostPersistence(
      directory: directory,
      secureStorage: secure,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );
    final reopened = await host.readSettings(first, changed);
    expect(reopened.values, migrated.values);
    expect(reopened.migratedIds, isEmpty);
    expect(reopened.revision, migrated.revision);
  });

  test('explicit recovery accepts malformed or wrong-length OS key, not read failure', () async {
    for (final id in [first, second]) {
      final initial = await host.readSettings(id, manifest);
      await host.patchSettings(
        id,
        manifest,
        expectedRevision: initial.revision,
        changes: [SetPluginSetting('name', id), ReplacePluginSecret('token', 'secret-$id')],
      );
      expect(
        await host.storage(
          id,
          PluginStorageCommand.set('durable', id),
          null,
        ),
        _success(null),
      );
    }
    await expectLater(host.recoverLostKey(confirmed: true), throwsA(isA<PluginKeyUnavailable>()));
    for (final unusable in ['not-base64', base64Encode(List<int>.filled(12, 4))]) {
      secure.value = unusable;
      final oldView = await host.readSettings(first, manifest);
      await expectLater(
        host.patchSettings(
          first,
          manifest,
          expectedRevision: oldView.revision,
          changes: const [ReplacePluginSecret('token', 'cannot-write')],
        ),
        throwsA(isA<PluginKeyUnavailable>()),
      );
      expect(oldView.secretsPresent, {'token'});
      await expectLater(host.recoverLostKey(confirmed: false), throwsArgumentError);
      secure.unavailable = true;
      await expectLater(host.recoverLostKey(confirmed: true), throwsA(isA<PluginKeyUnavailable>()));
      secure.unavailable = false;

      await host.recoverLostKey(confirmed: true);
      for (final id in [first, second]) {
        final recovered = await host.readSettings(id, manifest);
        expect(recovered.secretsPresent, isEmpty);
        expect(recovered.values['name'], id);
        expect(
          await host.storage(
            id,
            PluginStorageCommand.get('durable'),
            null,
          ),
          _success(id),
        );
        await host.patchSettings(
          id,
          manifest,
          expectedRevision: recovered.revision,
          changes: [ReplacePluginSecret('token', 'renewed-$id')],
        );
        expect((await host.readSettings(id, manifest)).secretsPresent, {'token'});
      }
    }
  });

  test('per-install storage is isolated, bounded and rolls back an oversized batch', () async {
    expect(
      await host.storage(
        first,
        PluginStorageCommand.get('absent'),
        null,
      ),
      _success(null),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.has('absent'),
        null,
      ),
      _success(false),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.remove('absent'),
        null,
      ),
      _success(false),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.set('nested', {'null': null}),
        null,
      ),
      _success(null),
    );
    expect(
      await host.storage(
        second,
        PluginStorageCommand.get('nested'),
        null,
      ),
      _success(null),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
          'operations': [
            {'method': 'set', 'key': 'nested', 'value': 7},
            {'method': 'set', 'key': 'big', 'value': 'x' * 32768},
          ],
        }),
        null,
      ),
      _failure(PluginStorageFailureCode.invalidValue),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.get('nested'),
        null,
      ),
      _success({'null': null}),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.batch([
          PluginStorageMutation.put('nested', 7),
          PluginStorageMutation.remove('nested'),
          PluginStorageMutation.put('nested', false),
        ]),
        null,
      ),
      _success(null),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.get('nested'),
        null,
      ),
      _success(false),
    );
  });
  test('a forged plugin identity never selects another installation storage', () async {
    await host.storage(
      second,
      PluginStorageCommand.set('private', 'second-only'),
      null,
    );
    expect(
      () => PluginStorageCommand.fromNative(PluginHostOperation.storageGet, {
        'key': 'private',
        'pluginId': second,
      }),
      throwsA(isA<PluginProtocolException>()),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.get('private'),
        null,
      ),
      _success(null),
    );
    expect(
      await host.storage(
        second,
        PluginStorageCommand.get('private'),
        null,
      ),
      _success('second-only'),
    );
  });

  test('namespace byte, key and batch ceilings reject without partial commit', () async {
    final large = 'x' * 32766;
    for (var index = 0; index < 31; index++) {
      expect(
        await host.storage(
          first,
          PluginStorageCommand.set('k$index', large),
          null,
        ),
        _success(null),
      );
    }
    expect(
      await host.storage(
        first,
        PluginStorageCommand.set('k31', large),
        null,
      ),
      _failure(PluginStorageFailureCode.quotaExceeded),
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand.get('k31'),
        null,
      ),
      _success(null),
    );
    for (var start = 0; start < 1024; start += 64) {
      final operations = [
        for (var index = start; index < start + 64; index++)
          PluginStorageMutation.put('k$index', false),
      ];
      expect(
        await host.storage(
          second,
          PluginStorageCommand.batch(operations),
          null,
        ),
        _success(null),
      );
    }
    expect(
      await host.storage(
        second,
        PluginStorageCommand.set('k1024', false),
        null,
      ),
      _failure(PluginStorageFailureCode.quotaExceeded),
    );
    expect(
      await host.storage(
        second,
        PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
          'operations': [
            for (var index = 0; index < 65; index++) {'method': 'remove', 'key': 'k$index'},
          ],
        }),
        null,
      ),
      _failure(PluginStorageFailureCode.invalidValue),
    );
    expect(
      await host.storage(
        second,
        PluginStorageCommand.get('k0'),
        null,
      ),
      _success(false),
    );
    // A transient 1025th key is allowed when the ordered batch ends at 1024.
    expect(
      await host.storage(
        second,
        PluginStorageCommand.batch([
          PluginStorageMutation.put('replacement', {'ready': true}),
          PluginStorageMutation.remove('k0'),
        ]),
        null,
      ),
      _success(null),
    );
    expect(await host.storage(second, PluginStorageCommand.get('k0'), null), _success(null));
    expect(
      await host.storage(second, PluginStorageCommand.get('replacement'), null),
      _success({'ready': true}),
    );
  });

  test(
    'interrupted confirmed recovery resumes across installations without removing ordinary data',
    () async {
      for (final id in [first, second]) {
        final view = await host.readSettings(id, manifest);
        await host.patchSettings(
          id,
          manifest,
          expectedRevision: view.revision,
          changes: [ReplacePluginSecret('token', 'secret-$id'), SetPluginSetting('name', id)],
        );
        expect(
          await host.storage(
            id,
            PluginStorageCommand.set('retained', id),
            null,
          ),
          _success(null),
        );
      }
      await host.dispose();
      final secondFile = File('${directory.path}/plugin_$second.sqlite');
      final savedSecond = await secondFile.readAsBytes();
      await secondFile.writeAsString('corrupt SQLite file', flush: true);
      secure.value = null;
      host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      await expectLater(host.recoverLostKey(confirmed: true), throwsA(isA<Exception>()));
      expect(File('${directory.path}/recovery_pending').existsSync(), isTrue);
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('retained'),
          null,
        ),
        _success(first),
      );
      await host.dispose();
      await secondFile.writeAsBytes(savedSecond, flush: true);
      host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      await host.finishPendingRecovery();
      expect(File('${directory.path}/recovery_pending').existsSync(), isFalse);
      for (final id in [first, second]) {
        final view = await host.readSettings(id, manifest);
        expect(view.secretsPresent, isEmpty);
        expect(view.values['name'], id);
        expect(
          await host.storage(
            id,
            PluginStorageCommand.get('retained'),
            null,
          ),
          _success(id),
        );
      }
    },
  );

  test(
    'cancelled write, malformed values and UTF-8 key bounds leave durable state unchanged',
    () async {
      final cancellation = PluginCancellationController();
      final pending = host.storage(
        first,
        PluginStorageCommand.set('cancelled', 4),
        cancellation.token,
      );
      cancellation.cancel();
      expect(await pending, _failure(PluginStorageFailureCode.capabilityDenied));
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('cancelled'),
          null,
        ),
        _success(null),
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
            'key': 'missing',
            'value': null,
          }),
          null,
        ),
        _failure(PluginStorageFailureCode.invalidValue),
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand.set('é' * 64, false),
          null,
        ),
        _success(null),
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
            'key': 'é' * 65,
            'value': true,
          }),
          null,
        ),
        _failure(PluginStorageFailureCode.invalidKey),
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('é' * 64),
          null,
        ),
        _success(false),
      );
      await host.dispose();
      host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('é' * 64),
          null,
        ),
        _success(false),
      );
    },
  );
  test(
    'queued cancelled write is skipped while earlier same-install commit remains durable',
    () async {
      final firstWrite = host.storage(
        first,
        PluginStorageCommand.batch([
          for (var index = 0; index < 64; index++)
            PluginStorageMutation.put('earlier-$index', index),
        ]),
        null,
      );
      final cancellation = PluginCancellationController();
      final queued = host.storage(
        first,
        PluginStorageCommand.set('cancelled-after-queue', true),
        cancellation.token,
      );
      cancellation.cancel();

      expect(await firstWrite, _success(null));
      expect(await queued, _failure(PluginStorageFailureCode.capabilityDenied));
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('earlier-63'),
          null,
        ),
        _success(63),
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand.get('cancelled-after-queue'),
          null,
        ),
        _success(null),
      );
    },
  );
  test('cancellation during a real transaction rolls back all writes before commit', () async {
    final gate = _StorageTransactionGate();
    await runZoned(
      () async {
        await host.readSettings(first, manifest);
        expect(
          await host.storage(
            first,
            PluginStorageCommand.set('existing', 7),
            null,
          ),
          _success(null),
        );
        gate.pauseFirstWrite = true;
        final cancellation = PluginCancellationController();
        final pending = host.storage(
          first,
          PluginStorageCommand.batch([
            PluginStorageMutation.put('existing', 8),
            PluginStorageMutation.put('interrupted', 9),
          ]),
          cancellation.token,
        );
        try {
          await gate.writeStarted.future.timeout(const Duration(seconds: 5));
          cancellation.cancel();
        } finally {
          gate.release();
        }
        expect(await pending, _failure(PluginStorageFailureCode.capabilityDenied));
        expect(gate.storageCommits, 1); // Only the initial baseline write committed.
        expect(
          await host.storage(
            first,
            PluginStorageCommand.get('existing'),
            null,
          ),
          _success(7),
        );
        expect(
          await host.storage(
            first,
            PluginStorageCommand.get('interrupted'),
            null,
          ),
          _success(null),
        );
      },
      zoneValues: {#pluginHostStorageTransaction: gate},
    );
  });

  test(
    'prepared storage values and batch order survive caller mutations and database reopen',
    () async {
      final nested = <Object?>[
        'é\n',
        {'ready': true},
      ];
      final value = <String, Object?>{'nested': nested};
      final mutations = <PluginStorageMutation>[
        PluginStorageMutation.put('q"', value),
        PluginStorageMutation.put('ordered', 'first'),
        PluginStorageMutation.remove('ordered'),
        PluginStorageMutation.put('ordered', 'last'),
      ];
      final command = PluginStorageCommand.batch(mutations);
      final pending = host.storage(first, command, null);
      nested.clear();
      value.clear();
      mutations.clear();
      expect(await pending, _success(null));
      await host.dispose();
      host = PluginHostPersistence(
        directory: directory,
        secureStorage: secure,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      expect(
        await host.storage(first, PluginStorageCommand.get('q"'), null),
        _success({
          'nested': [
            'é\n',
            {'ready': true},
          ],
        }),
      );
      expect(
        await host.storage(first, PluginStorageCommand.get('ordered'), null),
        _success('last'),
      );
    },
  );

  test('cancellation after Drift starts commit leaves the result durable across reopen', () async {
    final gate = _StorageTransactionGate();
    await runZoned(
      () async {
        await host.readSettings(first, manifest);
        gate.pauseCommit = true;
        final cancellation = PluginCancellationController();
        final pending = host.storage(
          first,
          PluginStorageCommand.set('committed', {'ready': true}),
          cancellation.token,
        );
        var completed = false;
        unawaited(pending.then((_) => completed = true));
        try {
          await gate.commitStarted.future.timeout(const Duration(seconds: 5));
          expect(gate.commitFinished, isFalse);
          cancellation.cancel();
          await Future<void>.delayed(Duration.zero);
          expect(
            completed,
            isFalse,
            reason: 'Cancellation cannot detach an already-started commit',
          );
        } finally {
          gate.release();
        }
        expect(await pending, _success(null));
        await host.dispose();
        host = PluginHostPersistence(
          directory: directory,
          secureStorage: secure,
          currentLocale: () => LocaleTag.tryParse('en')!,
        );
        expect(
          await host.storage(
            first,
            PluginStorageCommand.get('committed'),
            null,
          ),
          _success({'ready': true}),
        );
      },
      zoneValues: {#pluginHostStorageTransaction: gate},
    );
  });

  test('plugin log ring redacts nested details and evicts oldest at 256 entries', () {
    final logs = PluginLogStore()..retainSecrets(first, ['credential']);
    for (var index = 0; index < 257; index++) {
      expect(
        logs.add(
          first,
          manifest.id.value,
          manifest.version.value,
          'invocation',
          PluginHostLog.tryCreate(
            level: PluginHostLogLevel.warn,
            message: 'entry-$index credential',
            details: {
              'nested': ['credential'],
            },
          )!,
          callId: index + 1,
        ),
        isTrue,
      );
    }
    final view = logs.read(first, level: 'warn');
    expect(view.entries, hasLength(256));
    expect(view.entries.first.message, 'entry-1 [REDACTED]');
    expect(view.entries.last.message, 'entry-256 [REDACTED]');
    expect(view.entries.last.details, {
      'nested': ['[REDACTED]'],
    });
    final entry = PluginHostLog.tryCreate(
      level: PluginHostLogLevel.debug,
      message: 'credential' * 200,
    )!;
    expect(logs.add(first, 'plugin', '1', 'invocation', entry), isTrue);
    logs.drop(first, 1);
    expect(logs.read(first).droppedCount, 1);
    logs.clear(first);
    expect(logs.read(first).entries, isEmpty);
    expect(logs.read(first).droppedCount, 0);
  });

  test('ordinary clear retains redaction while drained retirement releases it', () {
    final logs = PluginLogStore();
    addTearDown(logs.dispose);
    PluginHostLog message(String value) => PluginHostLog.tryCreate(
      level: PluginHostLogLevel.info,
      message: value,
      details: {'credential': value},
    )!;
    void append(String id, String value) {
      expect(logs.add(id, 'plugin', '1', 'invocation', message(value)), isTrue);
    }

    logs
      ..retainSecrets(first, ['old-credential'])
      ..retainSecrets(second, ['sibling-credential']);
    append(first, 'old-credential');
    append(second, 'sibling-credential');
    logs
      ..drop(first, 3)
      ..clear(first);
    append(first, 'old-credential');
    expect(logs.read(first).entries.single.message, '[REDACTED]');
    expect(logs.read(first).entries.single.details, {'credential': '[REDACTED]'});
    logs
      ..drop(first, 2)
      ..retire(first)
      ..retire(first);
    expect(logs.read(first).entries, isEmpty);
    expect(logs.read(first).droppedCount, 0);
    expect(logs.read(second).entries.single.message, '[REDACTED]');

    // A new, independently admitted diagnostic lifetime must not inherit old
    // plaintext vocabulary. Ordinary clear above must retain it for old work.
    logs.retainSecrets(first, ['new-credential']);
    append(first, 'old-credential new-credential');
    expect(logs.read(first).entries.single.message, 'old-credential [REDACTED]');
    logs.retire(first);
    append(second, 'sibling-credential');
    expect(logs.read(second).entries, hasLength(2));
    expect(logs.read(second).entries.every((entry) => entry.message == '[REDACTED]'), isTrue);
  });
  test('journal rejects metadata-over-limit entries and evicts oldest globally at 8 MiB', () {
    final logs = PluginLogStore();
    final rejectedId = host.newInstallationId();
    expect(
      logs.add(
        rejectedId,
        'dev.example.long-log',
        '1.0.0',
        'invocation',
        PluginHostLog.tryCreate(
          level: PluginHostLogLevel.warn,
          message: 'large',
          details: {'payload': 'x' * 8100},
        )!,
      ),
      isFalse,
    );
    expect(logs.read(rejectedId).droppedCount, 1);

    final ids = [for (var index = 0; index < 9; index++) host.newInstallationId()];
    final payload = {'payload': 'x' * 6000};
    for (final id in ids) {
      for (var index = 0; index < 256; index++) {
        expect(
          logs.add(
            id,
            'dev.example.log-$id',
            '1.0.0',
            'invocation',
            PluginHostLog.tryCreate(
              level: PluginHostLogLevel.info,
              message: '$index',
              details: payload,
            )!,
          ),
          isTrue,
        );
      }
    }
    final oldest = logs.read(ids.first).entries;
    expect(oldest.length, lessThan(logs.read(ids.last).entries.length));
    if (oldest.isNotEmpty) expect(int.parse(oldest.first.message), greaterThan(0));
    expect(logs.read(ids.last).entries.last.message, '255');
  });

  test('typed journal admission owns details and rejects redaction growth exactly once', () {
    final logs = PluginLogStore()..retainSecrets(first, ['x']);
    final details = <String, Object?>{
      'nested': <Object?>['safe'],
    };
    final admitted = PluginHostLog.tryCreate(
      level: PluginHostLogLevel.info,
      message: 'safe',
      details: details,
    )!;
    (details['nested']! as List<Object?>).add('late');
    expect(
      logs.add(first, manifest.id.value, manifest.version.value, 'invocation', admitted, callId: 7),
      isTrue,
    );
    final saved = logs.read(first).entries.single;
    expect(saved.pluginId, manifest.id.value);
    expect(saved.version, manifest.version.value);
    expect(saved.invocationId, 'invocation');
    expect(saved.callId, 7);
    expect(saved.details, {
      'nested': ['safe'],
    });
    expect(() => (saved.details! as Map<String, Object?>)['late'] = true, throwsUnsupportedError);
    final grows = PluginHostLog.tryCreate(
      level: PluginHostLogLevel.warn,
      message: 'safe',
      details: {'nested': 'x' * 1000},
    )!;
    expect(logs.add(first, 'plugin', '1', 'invocation', grows), isFalse);
    expect(logs.read(first).entries, hasLength(1));
    expect(logs.read(first).droppedCount, 1);
    logs.dispose();
    expect(logs.add(first, 'plugin', '1', 'late', admitted), isFalse);
    logs.drop(first, 1);
    expect(logs.read(first).entries, isEmpty);
    expect(logs.read(first).droppedCount, 0);
  });
}

final class _TestKeyStore extends FlutterSecureStorage {
  String? value;
  bool unavailable = false;
  int reads = 0;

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

final class _StorageTransactionGate extends QueryInterceptor {
  final writeStarted = Completer<void>();
  final commitStarted = Completer<void>();
  final _released = Completer<void>();
  bool pauseFirstWrite = false;
  bool pauseCommit = false;
  bool commitFinished = false;
  int storageCommits = 0;

  void release() {
    if (!_released.isCompleted) _released.complete();
  }

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) {
    if (!pauseFirstWrite || !statement.contains('plugin_storage_entries')) {
      return executor.runInsert(statement, args);
    }
    pauseFirstWrite = false;
    final writing = executor.runInsert(statement, args);
    writeStarted.complete();
    return _released.future.then((_) => writing);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) {
    storageCommits++;
    if (!pauseCommit) return inner.send();
    pauseCommit = false;
    final committing = inner.send().whenComplete(() => commitFinished = true);
    commitStarted.complete();
    return _released.future.then((_) => committing);
  }
}

Matcher _success(Object? value) =>
    isA<PluginStorageSuccess>().having((outcome) => outcome.value, 'value', value);

Matcher _failure(PluginStorageFailureCode code) =>
    isA<PluginStorageFailure>().having((outcome) => outcome.error, 'error', code);
