import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_v1.dart';
import 'package:shinga/features/plugins/data/plugin_application.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

const _fixtureManifest = '''
{"manifestVersion":1,"id":"dev.example.minimal","name":"Minimal Source",
 "version":"1.0.0","pluginApiVersion":">=1.0.0 <2.0.0","entry":"index.dart"}
''';
const _fixtureSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';

final class _ControlledStorage extends FlutterSecureStorage {
  final entered = Completer<void>();
  final release = Completer<void>();
  final values = <String, String>{};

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
    if (!entered.isCompleted) entered.complete();
    await release.future;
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
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late PluginHostPersistence persistence;
  late PluginNetworkService network;
  late PluginSigningIdentity identity;
  late PluginApplication app;
  late _ControlledStorage storage;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('plugin-lifecycle-');
    storage = _ControlledStorage();
    final locale = LocaleTag.tryParse('en')!;
    persistence = PluginHostPersistence(directory: directory, currentLocale: () => locale);
    network = PluginNetworkService();
    identity = PluginSigningIdentity(secureStorage: storage);
    app = await PluginApplication.open(
      persistence: persistence,
      network: network,
      signingIdentity: identity,
      currentLocale: () => locale,
      platform: 'windows',
    );
  });

  tearDown(() async {
    if (!storage.release.isCompleted) storage.release.complete();
    await app.dispose();
    await identity.dispose();
    await network.dispose();
    await persistence.dispose();
    await directory.delete(recursive: true);
  });

  test(
    'old signed integer manifest rejects one record without rewriting either snapshot',
    () async {
      await app.dispose();
      final validManifest = utf8.encode(_fixtureManifest);
      final source = utf8.encode(_fixtureSource);
      final legacyJson = jsonDecode(_fixtureManifest) as Map<String, dynamic>;
      legacyJson['id'] = 'dev.example.legacy';
      legacyJson['pluginApiVersion'] = 1;
      final legacyManifest = utf8.encode(jsonEncode(legacyJson));
      final format = SignatureFormatV1();
      final seed = List<int>.generate(32, (index) => index);
      String base64(List<int> value) => base64Url.encode(value).replaceAll('=', '');
      Future<PluginRegistryEntry> add(
        String pluginId,
        String installationId,
        String snapshotId,
        List<int> manifest,
      ) async {
        final signature = await format.sign(seed, manifest, 'index.dart', source);
        final entry = PluginRegistryEntry(
          pluginId: pluginId,
          installationId: installationId,
          snapshotId: snapshotId,
          digest: base64(signature.digest),
          enabled: true,
          origin: 'imported',
          signerKey: base64(signature.publicKey),
          projectId: null,
          grantedHosts: pluginId == 'dev.example.legacy' ? const ['api.example.com'] : const [],
        );
        await persistence.registry.activate(entry, {
          'manifest.json': manifest,
          'index.dart': source,
          'signature.json': signature.toBytes(),
        });
        return entry;
      }

      final legacy = await add('dev.example.legacy', 'a' * 32, 'b' * 32, legacyManifest);
      final valid = await add('dev.example.minimal', 'c' * 32, 'd' * 32, validManifest);
      final legacyBefore = await persistence.registry.readSnapshot(legacy);
      final validBefore = await persistence.registry.readSnapshot(valid);
      final reports = <PluginRestoreFailure>[];
      app = await PluginApplication.open(
        persistence: persistence,
        network: network,
        signingIdentity: identity,
        currentLocale: () => LocaleTag.tryParse('en')!,
        platform: 'windows',
        onRestoreFailure: reports.add,
      );
      expect(app.manager.restoreFailures, hasLength(1));
      expect(reports, hasLength(1));
      expect(reports.single.reference, app.manager.restoreFailures.single.reference);
      expect(reports.single.diagnosticCodes, app.manager.restoreFailures.single.diagnosticCodes);
      expect(
        app.manager.restoreFailures.single.reference,
        SourceReference(
          pluginId: 'dev.example.legacy',
          installationId: 'a' * 32,
        ),
      );
      expect(app.manager.restoreFailures.single.diagnosticCodes, isNotEmpty);
      expect(app.manager.installed, hasLength(1));
      expect(await persistence.registry.readSnapshot(legacy), legacyBefore);
      expect(await persistence.registry.readSnapshot(valid), validBefore);
      expect(persistence.registry.entries, hasLength(2));
      expect(legacy.grantedHosts, ['api.example.com']);
      await app.manager.uninstall(app.manager.restoreFailures.single.reference);
      expect(app.manager.restoreFailures, isEmpty);
      expect(persistence.registry.entries.single.pluginId, 'dev.example.minimal');
    },
  );

  test('reader resolves a snapshot reference through the current installation', () async {
    await app.dispose();
    final manifest = utf8.encode(_fixtureManifest);
    final source = utf8.encode(r'''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<Uri> getInitialReadUrl(SourceTitleId id) async =>
      Uri.parse('https://reader.example/current/${id.value}');
}
''');
    final signature = await SignatureFormatV1().sign(
      List<int>.generate(32, (index) => index),
      manifest,
      'index.dart',
      source,
    );
    String base64(List<int> value) => base64Url.encode(value).replaceAll('=', '');
    final record = PluginRegistryEntry(
      pluginId: 'dev.example.minimal',
      installationId: 'b' * 32,
      snapshotId: 'c' * 32,
      digest: base64(signature.digest),
      enabled: true,
      origin: 'imported',
      signerKey: base64(signature.publicKey),
      projectId: null,
      grantedHosts: const [],
    );
    await persistence.registry.activate(record, {
      'manifest.json': manifest,
      'index.dart': source,
      'signature.json': signature.toBytes(),
    });
    app = await PluginApplication.open(
      persistence: persistence,
      network: network,
      signingIdentity: identity,
      currentLocale: () => LocaleTag.tryParse('en')!,
      platform: 'windows',
    );
    final result = await app.catalog.getInitialReadUrl(
      SourceTitleReference(
        SourceReference(pluginId: record.pluginId, installationId: 'a' * 32),
        'saved-title',
      ),
    );
    expect(result, isA<SourceSuccess<Uri>>());
    final success = result as SourceSuccess<Uri>;
    expect(success.value, Uri.parse('https://reader.example/current/saved-title'));
    expect(success.environment.source.installationId, record.installationId);
  });

  test('temporary page failure retains cursor and retired flow stays terminal', () async {
    await app.dispose();
    final manifest = utf8.encode(_fixtureManifest);
    final source = utf8.encode('''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    if (request.continuation == null) return SourceSearchResult(items: [], nextContinuation: 'cursor');
    if (request.continuation != 'cursor') throw const SourceInvalidRequestException();
    if (await context.storage.get('attempted') == null) {
      await context.storage.set('attempted', true);
      throw const SourceTemporarilyUnavailableException();
    }
    return SourceSearchResult(items: []);
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''');
    final signature = await SignatureFormatV1().sign(
      List<int>.generate(32, (index) => index),
      manifest,
      'index.dart',
      source,
    );
    String base64(List<int> value) => base64Url.encode(value).replaceAll('=', '');
    final record = PluginRegistryEntry(
      pluginId: 'dev.example.minimal',
      installationId: 'b' * 32,
      snapshotId: 'c' * 32,
      digest: base64(signature.digest),
      enabled: true,
      origin: 'imported',
      signerKey: base64(signature.publicKey),
      projectId: null,
      grantedHosts: const [],
    );
    await persistence.registry.activate(record, {
      'manifest.json': manifest,
      'index.dart': source,
      'signature.json': signature.toBytes(),
    });
    app = await PluginApplication.open(
      persistence: persistence,
      network: network,
      signingIdentity: identity,
      currentLocale: () => LocaleTag.tryParse('en')!,
      platform: 'windows',
    );
    final reference = app.manager.installed.single.reference;
    final flow = app.catalog.openLocalSearch(reference, CatalogSearchInput(query: 'test'));
    await flow.watch().firstWhere((states) => !states.single.loading);
    expect(flow.states.single.failure, isNull);
    expect(flow.states.single.hasMore, isTrue);
    await flow.loadMore(reference);
    expect(flow.states.single.failure, isNotNull);
    expect(flow.states.single.hasMore, isTrue);
    await flow.loadMore(reference);
    expect(flow.states.single.failure, isNull);
    expect(flow.states.single.hasMore, isFalse);
    await app.manager.setEnabled(reference, enabled: false);
    expect(flow.states.single.failure?.reason, isA<SourceChanged>());
    expect(flow.states.single.hasMore, isFalse);
    await flow.loadMore(reference);
    expect(flow.states.single.failure?.reason, isA<SourceChanged>());
    await flow.close();
  });

  test('closing during replacement prevents a new search session', () async {
    final boundary = app.catalog.createSearchController();
    await boundary.replaceGlobal('first');
    final replacement = boundary.replaceGlobal('second');
    late Future<void> closure;
    scheduleMicrotask(() => closure = boundary.close());
    await expectLater(replacement, throwsA(isA<SourceClosed>()));
    await closure;
  });

  test('application shutdown drains admitted export before signing authority closes', () async {
    final project = await app.authoring.createProject(
      manifestText: _fixtureManifest,
      sourceText: _fixtureSource,
    );
    await storage.entered.future;
    final export = app.authoring.exportZip(project);
    var disposed = false;
    final shutdown = app.dispose().then((_) => disposed = true);
    await Future<void>.value();
    expect(disposed, isFalse);
    storage.release.complete();
    final zip = await export;
    expect(zip, isNotEmpty);
    await shutdown;
    expect(disposed, isTrue);
    await identity.dispose();
  });
}
