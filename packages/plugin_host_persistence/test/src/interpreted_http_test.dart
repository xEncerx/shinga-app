import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test(
    'one composed installation persists only explicit cookie state and reinstall cannot inherit it',
    () async {
      final directory = await Directory.systemTemp.createTemp('interpreted-http-storage-');
      final persistence = PluginHostPersistence(
        directory: directory,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      final fixture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final cookies = <String?>[];
      fixture.listen((request) async {
        cookies.add(request.headers.value('cookie'));
        request.response.headers.add('set-cookie', 'a=1');
        request.response.headers.add('set-cookie', 'b=2');
        request.response.write('fixture');
        await request.response.close();
      });
      final network = PluginNetworkService(
        resolver: (_) async => [InternetAddress('8.8.8.8')],
        connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, fixture.port),
      );
      final host = PluginHostComposition(
        bindings: persistence.bindings,
        prepareStorage: persistence.prepareBinding,
        network: network,
      );
      try {
        final catalog = PluginProfileCatalog(
          apiRegistry: PluginApiRegistry(adapters: const [D4rtPluginApiV1Profile()]),
          runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
        );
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
                      'id': 'dev.shinga.http-storage',
                      'name': 'HTTP Storage',
                      'version': '1.0.0',
                      'pluginApiVersion': 1,
                      'entry': 'index.dart',
                      'permissions': {
                        'network': {
                          'hosts': ['api.example.com'],
                        },
                      },
                    }),
                  ),
                  'index.dart': utf8.encode(_source),
                },
              ),
            );
        expect(
          inspection,
          isA<ValidPluginPackage>(),
          reason: inspection.diagnostics.map((diagnostic) => diagnostic.code).join(','),
        );
        final valid = inspection as ValidPluginPackage;
        final oldId = persistence.newInstallationId();
        host.bind(
          valid.artifact,
          valid.manifest,
          oldId,
          platform: 'windows',
          grantedHosts: [NetworkHostPattern.tryParse('api.example.com')!],
        );
        final oldSession = (await host.prepare(valid.artifact, null))!;
        final executor = PluginRuntimeExecutor(
          catalog: catalog,
          scheduler: PluginInvocationScheduler(),
          currentLocale: () => LocaleTag.tryParse('en')!,
          hostCapabilities: host,
        );
        final first = await executor.invoke(
          artifact: valid.artifact,
          invocationId: 'http-persist-first',
          method: 'search',
          params: {'values': <String, Object?>{}},
          limits: PluginInvocationLimits(),
        );
        expect(first.isSuccess, isTrue, reason: first.error?.code);
        expect(first.result, {
          'items': <Object?>[],
          'nextContinuation': {'cookie': 'a=1; b=2'},
        });
        expect(cookies, [null, null, 'a=1; b=2']);
        final stored =
            await persistence.storage(oldId, PluginStorageCommand.get('manual-cookie'), null)
                as PluginStorageSuccess;
        expect(stored.value, 'a=1; b=2');
        final newId = persistence.newInstallationId();
        host.bind(valid.artifact, valid.manifest, newId, platform: 'windows');
        final nextSession = (await host.prepare(valid.artifact, null))!;
        expect(
          (await nextSession.call(PluginStorageCommand.get('manual-cookie'), null)
                  as PluginStorageSuccess)
              .value,
          isNull,
        );
        final command = PluginHttpCommand.fromNative({
          'method': 'GET',
          'url': 'http://api.example.com/',
          'responseKind': 'text',
          'followRedirects': true,
          'query': <Object?>[],
          'defaults': <String, String>{},
          'headers': <String, String>{},
          'timeoutMicros': null,
          'body': null,
        });
        expect(
          await nextSession.http(command, null),
          isA<PluginHttpFailure>().having(
            (failure) => failure.error,
            'missing grants',
            PluginHttpErrorCode.denied,
          ),
        );
        expect(
          await oldSession.http(command, null),
          isA<PluginHttpFailure>().having(
            (failure) => failure.error,
            'old installation',
            PluginHttpErrorCode.stopped,
          ),
        );
        expect(cookies.length, 3);
      } finally {
        await network.dispose();
        await fixture.close(force: true);
        await network.deferredCleanup;
        await persistence.dispose();
        await directory.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

const _source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final first = await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/'), responseKind: SourceHttpResponseKind.text);
    final cookie = first.headers['set-cookie']!.join('; ');
    await context.storage.set('manual-cookie', cookie);
    await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/'), responseKind: SourceHttpResponseKind.text);
    final restored = await context.storage.get('manual-cookie') as String;
    await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/'), responseKind: SourceHttpResponseKind.text, headers: {'Cookie': restored});
    return SourceSearchResult(items: const [], nextContinuation: {'cookie': restored});
  }
}
''';

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}
