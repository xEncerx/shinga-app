import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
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
            'id': 'dev.shinga.persistence',
            'name': 'Persistence fixture',
            'version': '1.0.0',
            'pluginApiVersion': 1,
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
          const PluginStorageCommand(PluginHostOperation.storageSet, {
            'key': 'counter',
            'value': {'n': 1},
          }),
          null,
        ),
        {'value': null},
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
          const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'counter'}),
          null,
        ),
        {
          'value': {'n': 1},
        },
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
          const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'counter'}),
          null,
        ),
        {
          'value': {'n': 1},
        },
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
        'id': 'dev.shinga.migrate',
        'name': 'Migration fixture',
        'version': '1.0.0',
        'pluginApiVersion': 1,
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
      expect(again.migratedIds, isEmpty);
      expect(again.revision, migrated.revision);
    },
  );

  test('a stale patch preserves the preceding manifest migration across reopen', () async {
    PluginManifest selectionManifest(String option) => const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.shinga.cas-migration',
            'name': 'CAS migration',
            'version': '1.0.0',
            'pluginApiVersion': 1,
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
      'id': 'dev.shinga.selection-migration',
      'name': 'Selection migration',
      'version': '1.0.0',
      'pluginApiVersion': 1,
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
          PluginStorageCommand(PluginHostOperation.storageSet, {'key': 'durable', 'value': id}),
          null,
        ),
        {
          'value': null,
        },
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
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'durable'}),
            null,
          ),
          {'value': id},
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
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'absent'}),
        null,
      ),
      {'value': null},
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageHas, {'key': 'absent'}),
        null,
      ),
      {'value': false},
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageRemove, {'key': 'absent'}),
        null,
      ),
      {'value': false},
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageSet, {
          'key': 'nested',
          'value': {'null': null},
        }),
        null,
      ),
      {'value': null},
    );
    expect(
      await host.storage(
        second,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'nested'}),
        null,
      ),
      {'value': null},
    );
    expect(
      await host.storage(
        first,
        PluginStorageCommand(PluginHostOperation.storageBatch, {
          'operations': [
            {'method': 'set', 'key': 'nested', 'value': 7},
            {'method': 'set', 'key': 'big', 'value': 'x' * 32768},
          ],
        }),
        null,
      ),
      {'code': 'storage.invalid_value'},
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'nested'}),
        null,
      ),
      {
        'value': {'null': null},
      },
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageBatch, {
          'operations': [
            {'method': 'set', 'key': 'nested', 'value': 7},
            {'method': 'remove', 'key': 'nested'},
            {'method': 'set', 'key': 'nested', 'value': false},
          ],
        }),
        null,
      ),
      {'value': null},
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'nested'}),
        null,
      ),
      {'value': false},
    );
  });
  test('a forged plugin identity never selects another installation storage', () async {
    await host.storage(
      second,
      const PluginStorageCommand(PluginHostOperation.storageSet, {
        'key': 'private',
        'value': 'second-only',
      }),
      null,
    );
    await expectLater(
      host.storage(
        first,
        PluginStorageCommand(PluginHostOperation.storageGet, {
          'key': 'private',
          'pluginId': second,
        }),
        null,
      ),
      throwsA(isA<PluginProtocolException>()),
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'private'}),
        null,
      ),
      {'value': null},
    );
    expect(
      await host.storage(
        second,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'private'}),
        null,
      ),
      {
        'value': 'second-only',
      },
    );
  });

  test('namespace byte, key and batch ceilings reject without partial commit', () async {
    final large = 'x' * 32766;
    for (var index = 0; index < 31; index++) {
      expect(
        await host.storage(
          first,
          PluginStorageCommand(PluginHostOperation.storageSet, {'key': 'k$index', 'value': large}),
          null,
        ),
        {'value': null},
      );
    }
    expect(
      await host.storage(
        first,
        PluginStorageCommand(PluginHostOperation.storageSet, {'key': 'k31', 'value': large}),
        null,
      ),
      {'code': 'storage.quota_exceeded'},
    );
    expect(
      await host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'k31'}),
        null,
      ),
      {'value': null},
    );
    for (var start = 0; start < 1024; start += 64) {
      final operations = [
        for (var index = start; index < start + 64; index++)
          {'method': 'set', 'key': 'k$index', 'value': false},
      ];
      expect(
        await host.storage(
          second,
          PluginStorageCommand(PluginHostOperation.storageBatch, {'operations': operations}),
          null,
        ),
        {'value': null},
      );
    }
    expect(
      await host.storage(
        second,
        const PluginStorageCommand(PluginHostOperation.storageSet, {
          'key': 'k1024',
          'value': false,
        }),
        null,
      ),
      {'code': 'storage.quota_exceeded'},
    );
    expect(
      await host.storage(
        second,
        PluginStorageCommand(PluginHostOperation.storageBatch, {
          'operations': [
            for (var index = 0; index < 65; index++) {'method': 'remove', 'key': 'k$index'},
          ],
        }),
        null,
      ),
      {'code': 'storage.invalid_value'},
    );
    expect(
      await host.storage(
        second,
        const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'k0'}),
        null,
      ),
      {'value': false},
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
            PluginStorageCommand(PluginHostOperation.storageSet, {'key': 'retained', 'value': id}),
            null,
          ),
          {'value': null},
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
          const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'retained'}),
          null,
        ),
        {'value': first},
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
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'retained'}),
            null,
          ),
          {
            'value': id,
          },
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
        const PluginStorageCommand(PluginHostOperation.storageSet, {
          'key': 'cancelled',
          'value': 4,
        }),
        cancellation.token,
      );
      cancellation.cancel();
      expect(await pending, {'code': 'capability.denied'});
      expect(
        await host.storage(
          first,
          const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'cancelled'}),
          null,
        ),
        {'value': null},
      );
      expect(
        await host.storage(
          first,
          const PluginStorageCommand(PluginHostOperation.storageSet, {
            'key': 'missing',
            'value': null,
          }),
          null,
        ),
        {'code': 'storage.invalid_value'},
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand(PluginHostOperation.storageSet, {'key': 'é' * 64, 'value': false}),
          null,
        ),
        {'value': null},
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand(PluginHostOperation.storageSet, {'key': 'é' * 65, 'value': true}),
          null,
        ),
        {'code': 'storage.invalid_key'},
      );
      expect(
        await host.storage(
          first,
          PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'é' * 64}),
          null,
        ),
        {'value': false},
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
          PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'é' * 64}),
          null,
        ),
        {'value': false},
      );
    },
  );
  test(
    'queued cancelled write is skipped while earlier same-install commit remains durable',
    () async {
      final firstWrite = host.storage(
        first,
        PluginStorageCommand(PluginHostOperation.storageBatch, {
          'operations': [
            for (var index = 0; index < 64; index++)
              {'method': 'set', 'key': 'earlier-$index', 'value': index},
          ],
        }),
        null,
      );
      final cancellation = PluginCancellationController();
      final queued = host.storage(
        first,
        const PluginStorageCommand(PluginHostOperation.storageSet, {
          'key': 'cancelled-after-queue',
          'value': true,
        }),
        cancellation.token,
      );
      cancellation.cancel();

      expect(await firstWrite, {'value': null});
      expect(await queued, {'code': 'capability.denied'});
      expect(
        await host.storage(
          first,
          const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'earlier-63'}),
          null,
        ),
        {'value': 63},
      );
      expect(
        await host.storage(
          first,
          const PluginStorageCommand(PluginHostOperation.storageGet, {
            'key': 'cancelled-after-queue',
          }),
          null,
        ),
        {
          'value': null,
        },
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
            const PluginStorageCommand(PluginHostOperation.storageSet, {
              'key': 'existing',
              'value': 7,
            }),
            null,
          ),
          {
            'value': null,
          },
        );
        gate.pauseFirstWrite = true;
        final cancellation = PluginCancellationController();
        final pending = host.storage(
          first,
          const PluginStorageCommand(PluginHostOperation.storageBatch, {
            'operations': [
              {'method': 'set', 'key': 'existing', 'value': 8},
              {'method': 'set', 'key': 'interrupted', 'value': 9},
            ],
          }),
          cancellation.token,
        );
        try {
          await gate.writeStarted.future.timeout(const Duration(seconds: 5));
          cancellation.cancel();
        } finally {
          gate.release();
        }
        expect(await pending, {'code': 'capability.denied'});
        expect(gate.storageCommits, 1); // Only the initial baseline write committed.
        expect(
          await host.storage(
            first,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'existing'}),
            null,
          ),
          {'value': 7},
        );
        expect(
          await host.storage(
            first,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'interrupted'}),
            null,
          ),
          {
            'value': null,
          },
        );
      },
      zoneValues: {#pluginHostStorageTransaction: gate},
    );
  });

  test('cancellation after Drift starts commit leaves the result durable across reopen', () async {
    final gate = _StorageTransactionGate();
    await runZoned(
      () async {
        await host.readSettings(first, manifest);
        gate.pauseCommit = true;
        final cancellation = PluginCancellationController();
        final pending = host.storage(
          first,
          const PluginStorageCommand(PluginHostOperation.storageSet, {
            'key': 'committed',
            'value': {'ready': true},
          }),
          cancellation.token,
        );
        try {
          await gate.commitStarted.future.timeout(const Duration(seconds: 5));
          expect(gate.commitFinished, isFalse);
          cancellation.cancel();
        } finally {
          gate.release();
        }
        expect(await pending, {'value': null});
        await host.dispose();
        host = PluginHostPersistence(
          directory: directory,
          secureStorage: secure,
          currentLocale: () => LocaleTag.tryParse('en')!,
        );
        expect(
          await host.storage(
            first,
            const PluginStorageCommand(PluginHostOperation.storageGet, {'key': 'committed'}),
            null,
          ),
          {
            'value': {'ready': true},
          },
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
          'warn',
          'entry-$index credential',
          {
            'nested': ['credential'],
          },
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
    expect(logs.add(first, 'plugin', '1', 'invocation', 'debug', 'é' * 1025, null), isFalse);
    expect(logs.read(first).droppedCount, 1);
    logs.clear(first);
    expect(logs.read(first).entries, isEmpty);
    expect(logs.read(first).droppedCount, 0);
  });
  test('journal rejects metadata-over-limit entries and evicts oldest globally at 8 MiB', () {
    final logs = PluginLogStore();
    final rejectedId = host.newInstallationId();
    expect(
      logs.add(
        rejectedId,
        'dev.shinga.long-log',
        '1.0.0',
        'invocation',
        'warn',
        'large',
        {'payload': 'x' * 8100},
      ),
      isFalse,
    );
    expect(logs.read(rejectedId).droppedCount, 1);

    final ids = [for (var index = 0; index < 9; index++) host.newInstallationId()];
    final payload = {'payload': 'x' * 6000};
    for (final id in ids) {
      for (var index = 0; index < 256; index++) {
        expect(
          logs.add(id, 'dev.shinga.log-$id', '1.0.0', 'invocation', 'info', '$index', payload),
          isTrue,
        );
      }
    }
    final oldest = logs.read(ids.first).entries;
    expect(oldest.length, lessThan(logs.read(ids.last).entries.length));
    if (oldest.isNotEmpty) expect(int.parse(oldest.first.message), greaterThan(0));
    expect(logs.read(ids.last).entries.last.message, '255');
  });
}

final class _TestKeyStore extends FlutterSecureStorage {
  String? value;
  bool unavailable = false;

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
