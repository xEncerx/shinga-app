import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart' show PluginHttpReply;
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:test/test.dart';

void main() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test(
    'interpreted login redirects expose cookies for an independently checked manual request',
    () async {
      expect(await runManualRedirectScenario(), {
        'loginStatus': 302,
        'cookies': 2,
        'loginBody': 'login-body',
        'finalUrl': 'http://api.example.com/login',
        'manualStatus': 200,
        'manualBody': 'welcome',
        'denied': 'http.denied',
        'malformedStatus': 302,
        'defaultStatus': 200,
        'defaultBody': 'followed',
        'requests': 6,
        'loginRequests': 1,
        'privateRequests': 1,
        'automaticCookie': false,
        'dnsLookups': 6,
        'connections': 6,
      });
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
  test(
    'unfollowed 3xx retains explicit body decoding and bounds without interpreting Location',
    () async {
      expect(await runUnfollowedResponseScenario(), {
        'text': 'text-redirect',
        'json': true,
        'repeatedLocations': 2,
        'bytes': [1, 2, 3],
        'jsonNull': true,
        'badJson': 'http.decode_failed',
        'badUtf8': 'http.decode_failed',
        'exactBytes': 8388608,
        'oneOver': 'http.response_too_large',
        'deepJson': 'http.decode_failed',
        'requests': 9,
      });
    },
  );
}

/// Uses real interpreted SDK requests to manage a login redirect without a cookie jar.
Future<Map<String, Object?>> runManualRedirectScenario() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final observed = <Map<String, Object?>>[];
  server.listen((request) async {
    observed.add({'path': request.uri.path, 'cookie': request.headers.value('cookie')});
    await request.drain<void>();
    switch (request.uri.path) {
      case '/login':
        request.response.statusCode = 302;
        request.response.headers.set('location', '/private');
        request.response.headers.add('set-cookie', 'session=approved; Path=/; HttpOnly');
        request.response.headers.add('set-cookie', 'secondary=two; Path=/');
        request.response.write('login-body');
      case '/private':
        if (request.headers.value('cookie') == 'session=approved; secondary=two') {
          request.response.write('welcome');
        } else {
          request.response.statusCode = 403;
          request.response.write('missing-cookie');
        }
      case '/denied-login':
        request.response.statusCode = 302;
        request.response.headers.set('location', 'http://denied.example.org/blocked');
        request.response.write('denied-location');
      case '/malformed':
        request.response.statusCode = 302;
        request.response.headers.set('location', 'http://[broken');
        request.response.write('malformed-location');
      case '/default':
        request.response.statusCode = 302;
        request.response.headers.set('location', '/default-target');
        request.response.headers.add('set-cookie', 'automatic=forbidden');
        request.response.write('discarded-by-default');
      case '/default-target':
        request.response.write('followed');
      default:
        request.response.statusCode = 404;
    }
    await request.response.close();
  });
  var resolutions = 0;
  var connections = 0;
  final network = PluginNetworkService(
    resolver: (_) async {
      resolutions++;
      return [InternetAddress('93.184.216.34')];
    },
    connector: (address, port) {
      connections++;
      if (address.address != '93.184.216.34' || port != 80) {
        throw StateError('Unchecked fixture connection');
      }
      return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
    },
  );
  final bindings = PluginInstallationBindings();
  final host = PluginHostComposition(
    bindings: bindings,
    network: network,
    prepareStorage: (binding, cancellation) async => _SnapshotSession(),
  );
  try {
    final catalog = PluginProfileCatalog(
      apiRegistry: PluginApiRegistry(adapters: const [D4rtPluginApiV1Profile()]),
      runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
    );
    final inspector = PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      catalog: catalog,
    );
    final inspected = await inspector.inspect(
      MemoryPluginPackageReader(
        files: {
          pluginManifestPath: utf8.encode(
            jsonEncode({
              'manifestVersion': 1,
              'id': 'dev.shinga.manual-redirect',
              'name': 'Manual Redirect',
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
          'index.dart': utf8.encode(_provider),
        },
      ),
    );
    if (inspected is! ValidPluginPackage) {
      throw StateError(
        'Inspection failed: ${inspected.diagnostics.map((item) => item.code).join(',')}',
      );
    }
    host.bind(
      inspected.artifact,
      inspected.manifest,
      'c' * 32,
      platform: 'windows',
      grantedHosts: [NetworkHostPattern.tryParse('api.example.com')!],
    );
    final executor = PluginRuntimeExecutor(
      catalog: catalog,
      scheduler: PluginInvocationScheduler(),
      currentLocale: () => LocaleTag.tryParse('en')!,
      hostCapabilities: host,
    );
    final response = await executor.invoke(
      artifact: inspected.artifact,
      invocationId: 'manual-redirect',
      method: 'search',
      params: {'values': <String, Object?>{}},
      limits: PluginInvocationLimits(),
    );
    if (!response.isSuccess) throw StateError('Invocation failed: ${response.error?.code}');
    final result = response.result! as Map<String, Object?>;
    final metadata = result['nextContinuation']! as Map<String, Object?>;
    if (metadata['loginStatus'] != 302 ||
        metadata['cookies'] != 2 ||
        metadata['loginBody'] != 'login-body' ||
        metadata['finalUrl'] != 'http://api.example.com/login' ||
        metadata['manualStatus'] != 200 ||
        metadata['manualBody'] != 'welcome' ||
        metadata['denied'] != 'http.denied' ||
        metadata['malformedStatus'] != 302 ||
        metadata['defaultStatus'] != 200 ||
        metadata['defaultBody'] != 'followed') {
      throw StateError('Wrong manual redirect DTO: $metadata');
    }
    final paths = observed.map((item) => item['path']).toList();
    const expected = [
      '/login',
      '/private',
      '/denied-login',
      '/malformed',
      '/default',
      '/default-target',
    ];
    if (paths.join(',') != expected.join(',') ||
        resolutions != 6 ||
        connections != 6 ||
        observed
            .where((item) => item['path'] != '/private')
            .any((item) => item['cookie'] != null) ||
        observed[1]['cookie'] != 'session=approved; secondary=two') {
      throw StateError('Unexpected redirect transport effects: $observed');
    }
    return {
      ...metadata,
      'requests': observed.length,
      'loginRequests': 1,
      'privateRequests': 1,
      'automaticCookie': false,
      'dnsLookups': resolutions,
      'connections': connections,
    };
  } finally {
    await bindings.dispose();
    await network.dispose();
    await server.close(force: true);
    await network.deferredCleanup;
  }
}

/// Exercises ordinary typed and bounded unfollowed responses over actual HTTP.
Future<Map<String, Object?>> runUnfollowedResponseScenario() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var requests = 0;
  server.listen((request) async {
    requests++;
    request.response.statusCode = 302;
    try {
      switch (request.uri.path) {
        case '/text':
          request.response.write('text-redirect');
        case '/json':
          request.response.statusCode = 307;
          request.response.headers.noFolding('location');
          request.response.headers.add('location', '/unused');
          request.response.headers.add('location', 'http://denied.example.org/unused');
          request.response.write('{"login":true}');
        case '/bytes':
          request.response.statusCode = 301;
          request.response.headers.set('location', 'http://[broken');
          request.response.add([1, 2, 3]);
        case '/null':
          request.response.statusCode = 303;
          request.response.headers.set('location', 'http://denied.example.org/unused');
          request.response.write('null');
        case '/bad-json':
          request.response.write('not-json');
        case '/bad-utf8':
          request.response.add([255]);
        case '/exact':
        case '/over':
          request.response.headers.set('content-encoding', 'gzip');
          request.response.add(
            gzip.encode(
              Uint8List(PluginHttpLimits.bodyBytes + (request.uri.path == '/over' ? 1 : 0)),
            ),
          );
        case '/deep':
          request.response.write('${'[' * 34}null${']' * 34}');
      }
      await request.response.close();
    } on Object {
      // Oversized response rejection can close this fixture's native writer.
      request.response.close().ignore();
    }
  });
  final network = PluginNetworkService(
    resolver: (_) async => [InternetAddress('8.8.8.8')],
    connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
  );
  final hosts = [NetworkHostPattern.tryParse('api.example.com')!];
  final session = network.bindInstallation('d' * 32, requestedHosts: hosts, grantedHosts: hosts);
  Future<PluginHttpOutcome> request(String path, String kind) => session.execute(
    PluginHttpCommand.fromNative({
      'method': 'GET',
      'url': 'http://api.example.com$path',
      'responseKind': kind,
      'followRedirects': false,
      'query': <Object?>[],
      'defaults': <String, String>{},
      'headers': <String, String>{},
      'timeoutMicros': null,
      'body': null,
    }),
    null,
  );
  Future<Map<String, Object?>> success(String path, String kind, int status) async {
    final outcome = await request(path, kind);
    if (outcome is! PluginHttpSuccess ||
        outcome.status != status ||
        outcome.finalUrl != 'http://api.example.com$path') {
      throw StateError('Unfollowed response was not retained at its current URL');
    }
    return PluginHttpReply('fixture', 1, outcome).decode();
  }

  String code(PluginHttpOutcome outcome) =>
      outcome is PluginHttpFailure ? outcome.error.id : 'success';
  try {
    final text = await success('/text', 'text', 302);
    final json = await success('/json', 'json', 307);
    final bytes = await success('/bytes', 'bytes', 301);
    final nullable = await success('/null', 'json', 303);
    final badJson = code(await request('/bad-json', 'json'));
    final badUtf8 = code(await request('/bad-utf8', 'text'));
    final exact = await success('/exact', 'bytes', 302);
    final over = code(await request('/over', 'bytes'));
    final deep = code(await request('/deep', 'json'));
    final locations = (json['headers']! as Map<String, List<String>>)['location']!;
    final binary = bytes['body']! as Uint8List;
    final exactBytes = (exact['body']! as Uint8List).length;
    if (text['body'] != 'text-redirect' ||
        (json['body']! as Map)['login'] != true ||
        locations.length != 2 ||
        binary.join(',') != '1,2,3' ||
        nullable['body'] != null ||
        badJson != 'http.decode_failed' ||
        badUtf8 != 'http.decode_failed' ||
        exactBytes != PluginHttpLimits.bodyBytes ||
        over != 'http.response_too_large' ||
        deep != 'http.decode_failed' ||
        requests != 9) {
      throw StateError('Unfollowed body decoding or bounds changed');
    }
    return {
      'text': text['body'],
      'json': true,
      'repeatedLocations': locations.length,
      'bytes': binary.toList(),
      'jsonNull': nullable['body'] == null,
      'badJson': badJson,
      'badUtf8': badUtf8,
      'exactBytes': exactBytes,
      'oneOver': over,
      'deepJson': deep,
      'requests': requests,
    };
  } finally {
    await network.dispose();
    await server.close(force: true);
    await network.deferredCleanup;
  }
}

final class _SnapshotSession implements PluginHostSession {
  @override
  PluginHostSnapshot get snapshot =>
      PluginHostSnapshot(settings: {}, platform: 'windows', locale: LocaleTag.tryParse('en')!);
  @override
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) async => const PluginStorageFailure(PluginStorageFailureCode.capabilityDenied);
  @override
  Future<PluginHttpOutcome> http(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) async => const PluginHttpFailure(PluginHttpErrorCode.denied);
  @override
  bool log(PluginHostLog entry, String invocationId, int callId) => true;
  @override
  void dropLogs(int count) {}
  @override
  void capture(String code, String invocationId, [int? callId]) {}
}

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}

const _provider = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final login = await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/login'), responseKind: SourceHttpResponseKind.text, followRedirects: false);
    final cookies = login.headers['set-cookie']!;
    final cookie = cookies.map((value) => value.split(';').first).join('; ');
    final location = login.finalUrl.resolve(login.headers['location']!.single);
    final manual = await context.http.request(method: 'GET', url: location, responseKind: SourceHttpResponseKind.text, headers: {'Cookie': cookie});
    final deniedLogin = await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/denied-login'), responseKind: SourceHttpResponseKind.text, followRedirects: false);
    var denied = '';
    try {
      await context.http.request(method: 'GET', url: deniedLogin.finalUrl.resolve(deniedLogin.headers['location']!.single), responseKind: SourceHttpResponseKind.text, headers: {'Cookie': cookie});
    } on SourceHttpException catch (error) {
      denied = error.code;
    }
    final malformed = await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/malformed'), responseKind: SourceHttpResponseKind.text, followRedirects: false);
    final ordinary = await context.http.request(method: 'GET', url: Uri.parse('http://api.example.com/default'), responseKind: SourceHttpResponseKind.text);
    return SourceSearchResult(items: [], nextContinuation: {'loginStatus': login.status, 'cookies': cookies.length, 'loginBody': (login.body as SourceHttpTextResponse).value, 'finalUrl': login.finalUrl.toString(), 'manualStatus': manual.status, 'manualBody': (manual.body as SourceHttpTextResponse).value, 'denied': denied, 'malformedStatus': malformed.status, 'defaultStatus': ordinary.status, 'defaultBody': (ordinary.body as SourceHttpTextResponse).value});
  }
}
''';
