import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/data/plugin_application.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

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
      platform: 'test',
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
    final manifest = await File('examples/plugins/minimal_source/manifest.json').readAsString();
    final source = await File('examples/plugins/minimal_source/index.dart').readAsString();
    final project = await app.authoring.createProject(manifestText: manifest, sourceText: source);
    await storage.entered.future;
    final export = app.authoring.exportZip(project);
    var disposed = false;
    final shutdown = app.dispose().then((_) => disposed = true);
    await Future<void>.delayed(Duration.zero);
    expect(disposed, isFalse);
    storage.release.complete();
    final zip = await export;
    expect(zip, isNotEmpty);
    await shutdown;
    expect(disposed, isTrue);
    await identity.dispose();
  });
}
