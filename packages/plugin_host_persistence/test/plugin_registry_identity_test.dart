import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_host_persistence/src/plugin_installation_store.dart';
import 'package:plugin_protocol/plugin_protocol.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('retirement rejects late work while draining admitted database operations', () async {
    final directory = await Directory.systemTemp.createTemp('retirement-');
    final store = PluginInstallationStore(directory);
    const id = '11111111111111111111111111111111';
    final started = Completer<void>();
    final release = Completer<void>();
    final operation = store.execute(id, (handle) async {
      started.complete();
      await release.future;
      await handle.settings.deleteSecrets();
    });
    await started.future;
    var retired = false;
    final retirement = store.retire(id).then((_) => retired = true);
    expect(() => store.execute(id, (_) async {}), throwsStateError);
    expect(retired, isFalse);
    release.complete();
    await operation;
    await retirement;
    expect(File('${directory.path}/plugin_$id.sqlite').existsSync(), isFalse);
    await store.dispose();
    await directory.delete(recursive: true);
  });

  for (final failRetirement in [false, true]) {
    test(
      'same registry retries interrupted ${failRetirement ? 'tombstone' : 'orphan'} recovery',
      () async {
        final directory = await Directory.systemTemp.createTemp('registry-retry-');
        final store = PluginInstallationStore(directory);
        final registry = PluginInstallationRegistry(directory, store);
        addTearDown(() async {
          await registry.dispose();
          await store.dispose();
          await directory.delete(recursive: true);
        });
        const current = '11111111111111111111111111111111';
        const snapshot = '22222222222222222222222222222222';
        const retired = '33333333333333333333333333333333';
        await registry.open();
        await registry.activate(
          PluginRegistryEntry(
            pluginId: 'dev.example.recovery',
            installationId: current,
            snapshotId: snapshot,
            digest: 'digest',
            enabled: true,
            origin: 'localProject',
            signerKey: null,
            projectId: '44444444444444444444444444444444',
            grantedHosts: [],
          ),
          {'index.dart': utf8.encode('retained source')},
        );
        await registry.dispose();
        final file = File('${directory.path}/registry.json');
        final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        json['retired'] = [retired];
        await file.writeAsString(jsonEncode(json));
        final database = File('${directory.path}/plugin_$retired.sqlite');
        await database.writeAsString('retired database');
        final orphan = File('${directory.path}/snapshots/orphan.pending');
        await orphan.writeAsString('uncommitted');
        final reopened = PluginInstallationRegistry(directory, store);
        addTearDown(reopened.dispose);
        const failure = FileSystemException('one-shot deletion failure');
        final fault = _RecoveryIo(failRetirement ? database.path : orphan.path, failure);
        await IOOverrides.runWithIOOverrides(() async {
          await expectLater(reopened.open(), throwsA(same(failure)));
          expect(
            (jsonDecode(await file.readAsString()) as Map)['retired'],
            failRetirement ? [retired] : isEmpty,
          );
          await reopened.open();
          expect(reopened.entries.single.pluginId, 'dev.example.recovery');
          expect(reopened.entries.single.installationId, current);
          expect(
            utf8.decode((await reopened.readSnapshot(reopened.entries.single))['index.dart']!),
            'retained source',
          );
          expect(database.existsSync(), isFalse);
          expect(orphan.existsSync(), isFalse);
          expect((jsonDecode(await file.readAsString()) as Map)['retired'], isEmpty);
        }, fault);
      },
    );
  }

  test('registry recovery completes committed deletion and removes orphan snapshots', () async {
    final directory = await Directory.systemTemp.createTemp('registry-');
    final secure = _SecureMemory();
    var host = PluginHostPersistence(
      directory: directory,
      currentLocale: () => LocaleTag.tryParse('en')!,
      secureStorage: secure,
    );
    await host.registry.open();
    final id = host.newInstallationId();
    final snapshot = host.newInstallationId();
    final entry = PluginRegistryEntry(
      pluginId: 'dev.example.source',
      installationId: id,
      snapshotId: snapshot,
      digest: 'digest',
      enabled: true,
      origin: 'localProject',
      signerKey: null,
      projectId: host.newInstallationId(),
      grantedHosts: [],
    );
    await host.registry.activate(entry, {
      'manifest.json': utf8.encode('{}'),
      'index.dart': utf8.encode('source'),
    });
    final manifest = const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': entry.pluginId,
            'name': 'Source',
            'version': '1.0.0',
            'pluginApiVersion': '>=1.0.0 <2.0.0',
            'entry': 'index.dart',
          }),
        )
        .manifest!;
    await host.readSettings(id, manifest);
    await host.dispose();
    final registryFile = File('${directory.path}/registry.json');
    final registry = jsonDecode(await registryFile.readAsString()) as Map<String, dynamic>;
    registry['entries'] = <Object?>[];
    registry['retired'] = [id];
    await registryFile.writeAsString(jsonEncode(registry), flush: true);
    await File('${directory.path}/plugin_$id.sqlite-wal').writeAsString('retired sidecar');
    await File('${directory.path}/snapshots/orphan.pending').writeAsString('uncommitted');
    host = PluginHostPersistence(
      directory: directory,
      currentLocale: () => LocaleTag.tryParse('en')!,
      secureStorage: secure,
    );
    await host.registry.open();
    expect(host.registry.entries, isEmpty);
    expect(
      await directory.list().where((entity) => entity.path.contains('plugin_$id')).toList(),
      isEmpty,
    );
    expect(await Directory('${directory.path}/snapshots').list().toList(), isEmpty);
    expect((jsonDecode(await registryFile.readAsString()) as Map)['retired'], isEmpty);
    await host.dispose();
    await directory.delete(recursive: true);
  });

  test('signing initialization is single-flight and failed secure reads never rotate', () async {
    final secure = _SecureMemory();
    var identity = PluginSigningIdentity(secureStorage: secure);
    final public = await Future.wait(List.generate(8, (_) => identity.readPublicInfo()));
    expect(public.map((info) => info.publicKey).toSet(), hasLength(1));
    expect(secure.writes, 1);
    final transfer = await identity.exportPrivateTransfer();
    await identity.dispose();
    secure.unavailable = true;
    identity = PluginSigningIdentity(secureStorage: secure);
    await expectLater(identity.readPublicInfo(), throwsStateError);
    await expectLater(identity.exportPrivateTransfer(), throwsStateError);
    expect(secure.writes, 1);
    secure.unavailable = false;
    expect(
      (await identity.importPrivateTransfer(transfer, confirmed: true)).publicKey,
      public.first.publicKey,
    );
    expect((await identity.readPublicInfo()).publicKey, public.first.publicKey);
    await identity.dispose();
    secure.values['plugin_ed25519_signing_identity'] = 'malformed';
    final writes = secure.writes;
    identity = PluginSigningIdentity(secureStorage: secure);
    await expectLater(identity.readPublicInfo(), throwsStateError);
    expect(secure.writes, writes);
    await identity.dispose();
  });
}

final class _SecureMemory extends FlutterSecureStorage {
  final Map<String, String> values = {};
  int writes = 0;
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
    if (unavailable) throw StateError('Secure storage unavailable');
    return values[key];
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
    if (unavailable) throw StateError('Secure storage unavailable');
    writes++;
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

final class _RecoveryIo extends IOOverrides {
  _RecoveryIo(this.target, this.failure);
  final String target;
  final FileSystemException failure;
  bool failed = false;
  File wrap(File file) => file.path.replaceAll(r'\', '/') == target.replaceAll(r'\', '/')
      ? _RecoveryFile(file, this)
      : file;
  @override
  File createFile(String path) => wrap(super.createFile(path));
  @override
  Directory createDirectory(String path) => _RecoveryDirectory(super.createDirectory(path), this);
}

final class _RecoveryDirectory implements Directory {
  _RecoveryDirectory(this.inner, this.fault);
  final Directory inner;
  final _RecoveryIo fault;
  @override
  Future<Directory> create({bool recursive = false}) => inner.create(recursive: recursive);
  @override
  Stream<FileSystemEntity> list({bool recursive = false, bool followLinks = true}) => inner
      .list(recursive: recursive, followLinks: followLinks)
      .map(
        (entity) => entity is File ? fault.wrap(entity) : entity,
      );
  @override
  String get path => inner.path;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _RecoveryFile implements File {
  _RecoveryFile(this.inner, this.fault);
  final File inner;
  final _RecoveryIo fault;
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    if (!fault.failed) {
      fault.failed = true;
      throw fault.failure;
    }
    return await inner.delete(recursive: recursive);
  }

  @override
  bool existsSync() => inner.existsSync();
  @override
  String get path => inner.path;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
