import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test('interpreted source cannot access the retired raw HTTP host function', () async {
    expect(await runHostileHttpScenario(), {
      'category': null,
      'code': null,
      'hostDispatches': 0,
      'dnsLookups': 0,
      'connections': 0,
      'requests': 0,
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
  test(
    'real interpreted sequential and parallel HTTP returns independently expected DTO',
    () async {
      expect(await runInterpretedHttpScenario(), {
        'requests': 11,
        'queryPayloadHops': 2,
        'parallel': 3,
        'setCookieValues': 2,
        'ordinaryStatus': 503,
        'title': 'Fixture Book / Fixture HTML',
        'implicitCredentials': false,
        'decodeFailure': 'http.decode_failed',
        'invalidMethod': 'http.invalid_request',
        'invalidInputs': List<String>.filled(6, 'http.invalid_request'),
        'hostDispatches': 11,
        'callTimeSnapshot': true,
        'invalidHeader': 'http.invalid_headers',
        'binaryBytes': 102400,
        'binaryFirst': 7,
        'binaryImmutable': true,
      });
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// Runs a real inspector/executor/SDK/network fixture and checks independent outcomes.
Future<Map<String, Object?>> runInterpretedHttpScenario({bool hostile = false}) async {
  final fixture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final htmlEntered = Completer<void>();
  final releaseHtml = Completer<void>();
  final observed = <Map<String, Object?>>[];
  fixture.listen((request) async {
    final body = await utf8.decoder.bind(request).join();
    observed.add({
      'method': request.method,
      'path': request.uri.path,
      'body': body,
      'query': request.uri.queryParametersAll,
      'cookie': request.headers.value('cookie'),
      'authorization': request.headers.value('authorization'),
      'x-local': request.headers.value('x-local'),
      'host': request.headers.host,
    });
    if (request.uri.path == '/json') {
      request.response.headers.add('set-cookie', 'first=1');
      request.response.headers.add('set-cookie', 'second=2');
      request.response.write('{"title":"Fixture Book"}');
    } else if (request.uri.path == '/html') {
      htmlEntered.complete();
      await releaseHtml.future;
      request.response.write('<h1>Fixture HTML</h1>');
    } else if (request.uri.path == '/redirect') {
      request.response.statusCode = 302;
      request.response.headers.set('location', '/echo');
    } else if (request.uri.path == '/binary') {
      request.response.add(List<int>.filled(102400, 7));
    } else if (request.uri.path == '/bad-json') {
      request.response.write('not json');
    } else if (request.uri.path == '/status') {
      request.response.statusCode = 503;
      request.response.write('Unavailable');
    } else {
      request.response.write('accepted');
    }
    await request.response.close();
  });
  var resolutions = 0;
  var connections = 0;
  _RecordingHttpAuthority? recorded;
  final network = PluginNetworkService(
    resolver: (_) async {
      resolutions++;
      return [InternetAddress('93.184.216.34')];
    },
    connector: (checked, port) {
      connections++;
      if (checked.address != '93.184.216.34' || port != 80) {
        throw StateError('Unchecked connector invocation');
      }
      return Socket.startConnect(InternetAddress.loopbackIPv4, fixture.port);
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
      apiAdapter: const D4rtPluginApiV1Profile(),
      runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
    );
    final inspector = PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      catalog: catalog,
    );
    final result = await inspector.inspect(
      MemoryPluginPackageReader(
        files: {
          pluginManifestPath: utf8.encode(
            jsonEncode({
              'manifestVersion': 1,
              'id': 'dev.example.http-fixture',
              'name': 'HTTP Fixture',
              'version': '1.0.0',
              'pluginApiVersion': '>=1.0.0 <2.0.0',
              'entry': 'index.dart',
              'permissions': {
                'network': {
                  'hosts': ['api.example.com'],
                },
              },
            }),
          ),
          'index.dart': utf8.encode(hostile ? _hostileProvider : _provider),
        },
      ),
    );
    if (result is! ValidPluginPackage) {
      throw StateError(
        'Inspection: ${result.diagnostics.map((diagnostic) => diagnostic.code).join(',')}',
      );
    }
    final hosts = [NetworkHostPattern.tryParse('api.example.com')!];
    recorded = _RecordingHttpAuthority(
      network.bindInstallation(
        'a' * 32,
        requestedHosts: hosts,
        grantedHosts: hosts,
      ),
    );
    bindings.bind(
      result.artifact,
      result.manifest,
      'a' * 32,
      platform: 'windows',
      http: recorded,
    );
    final executor = PluginRuntimeExecutor(
      catalog: catalog,
      scheduler: PluginInvocationScheduler(),
      currentLocale: () => LocaleTag.tryParse('en')!,
      hostCapabilities: host,
    );
    final pending = executor.invoke(
      artifact: result.artifact,
      invocationId: 'http-runtime-smoke',
      method: 'search',
      params: SourceSearchRequest(),
      limits: PluginInvocationLimits(),
    );
    if (!hostile) {
      await Future.any<void>([
        htmlEntered.future,
        pending.then((_) => throw StateError('Invocation ended before the HTTP request')),
      ]);
      var completed = false;
      unawaited(
        pending.then<void>(
          (_) => completed = true,
          onError: (Object _, StackTrace _) => completed = true,
        ),
      );
      await Future<void>.value();
      if (completed) throw StateError('Invocation completed before the HTTP response');
      releaseHtml.complete();
    }
    final response = await pending;
    if (hostile) {
      final category = response.error?.category.name;
      final code = response.error?.code;
      if (!response.isSuccess ||
          recorded.calls != 0 ||
          resolutions != 0 ||
          connections != 0 ||
          observed.isNotEmpty) {
        throw StateError('Forged interpreted HTTP reached host authority or was catchable');
      }
      return {
        'category': category,
        'code': code,
        'hostDispatches': recorded.calls,
        'dnsLookups': resolutions,
        'connections': connections,
        'requests': observed.length,
      };
    }
    if (!response.isSuccess) {
      throw StateError('Invocation: ${response.error?.code}');
    }
    final page = response.result! as SourceSearchResult;
    final title = page.items.single.title.resolve(LocaleTag.tryParse('en')!);
    final metadata = page.nextContinuation! as Map<String, Object?>;
    if (title != 'Fixture Book / Fixture HTML' ||
        metadata['cookies'] != 2 ||
        metadata['status'] != 503 ||
        metadata['parallel'] != 3) {
      throw StateError('Wrong HTTP result: $page');
    }
    if (metadata['decodeFailure'] != 'http.decode_failed' ||
        metadata['invalidMethod'] != 'http.invalid_request' ||
        metadata['invalidHeader'] != 'http.invalid_headers') {
      throw StateError('Unsafe HTTP failure boundary: $metadata');
    }
    final invalidInputs = metadata['invalidInputs']! as List<Object?>;
    if (invalidInputs.length != 6 ||
        invalidInputs.any((code) => code != 'http.invalid_request') ||
        recorded.calls != 11) {
      throw StateError('Invalid SDK inputs reached native HTTP authority: $metadata');
    }
    if (metadata['binaryBytes'] != 102400 ||
        metadata['binaryFirst'] != 7 ||
        metadata['binaryImmutable'] != true) {
      throw StateError('Binary HTTP reply damaged: $metadata');
    }
    final query = observed.where((entry) => entry['method'] == 'QUERY').toList();
    if (query.length != 2 ||
        query.any((entry) => entry['body'] != 'payload') ||
        observed.any((entry) => entry['cookie'] != null || entry['authorization'] != null)) {
      throw StateError('Wrong wire observations: $observed');
    }
    final get = observed.first;
    final sentQuery = get['query']! as Map<String, List<String>>;
    if (sentQuery['q']?.join(',') != 'one,two' || sentQuery['existing']?.single != 'retained') {
      throw StateError('Call-time query snapshot or existing query lost');
    }
    if (get['x-local'] != 'request' ||
        observed
            .skip(1)
            .any((entry) => entry['x-local'] != 'default' || entry['host'] != 'api.example.com')) {
      throw StateError('Defaults or logical Host lost: $observed');
    }
    final forms = observed.where((entry) => entry['method'] == 'POST').toList();
    if (forms.length != 2 ||
        !forms.any((entry) => entry['body'] == 'name=one&name=two') ||
        !forms.any((entry) => entry['body'] == '{"input":7}')) {
      throw StateError('Request encodings lost');
    }
    return {
      'requests': observed.length,
      'queryPayloadHops': query.length,
      'parallel': metadata['parallel'],
      'setCookieValues': metadata['cookies'],
      'ordinaryStatus': metadata['status'],
      'title': title,
      'implicitCredentials': false,
      'decodeFailure': metadata['decodeFailure'],
      'invalidMethod': metadata['invalidMethod'],
      'invalidInputs': invalidInputs,
      'hostDispatches': recorded.calls,
      'callTimeSnapshot': true,
      'invalidHeader': metadata['invalidHeader'],
      'binaryBytes': metadata['binaryBytes'],
      'binaryFirst': metadata['binaryFirst'],
      'binaryImmutable': metadata['binaryImmutable'],
    };
  } finally {
    if (!releaseHtml.isCompleted) releaseHtml.complete();
    await bindings.dispose();
    await network.dispose();
    await fixture.close(force: true);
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

const _provider = r'''
import 'dart:async';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final defaults = {'X-Local': 'default'};
    final http = context.http.withDefaults(headers: defaults);
    defaults['X-Local'] = 'changed';
    final query = [SourceHttpField('q', 'one'), SourceHttpField('q', 'two')];
    final headers = {'x-local': 'request'};
    final pending = http.request(method: 'GET', url: Uri.parse('http://api.example.com/json?existing=retained'), responseKind: SourceHttpResponseKind.json, query: query, headers: headers);
    query.clear();
    query.add(SourceHttpField('q', 'changed'));
    headers['x-local'] = 'changed';
    final json = await pending;
    final data = (json.body as SourceHttpJsonResponse).value as Map<String, Object?>;
    final html = await http.request(method: 'GET', url: Uri.parse('http://api.example.com/html'), responseKind: SourceHttpResponseKind.text);
    final htmlTitle = (html.body as SourceHttpTextResponse).value.replaceAll('<h1>', '').replaceAll('</h1>', '');
    await http.request(method: 'QUERY', url: Uri.parse('http://api.example.com/redirect'), responseKind: SourceHttpResponseKind.text, body: SourceHttpBody.text('payload'));
    await http.request(method: 'POST', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text, body: SourceHttpBody.form([SourceHttpField('name', 'one'), SourceHttpField('name', 'two')]));
    await http.request(method: 'POST', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text, body: SourceHttpBody.json({'input': 7}));
    final parallel = await Future.wait([
      http.request(method: 'GET', url: Uri.parse('http://api.example.com/binary'), responseKind: SourceHttpResponseKind.bytes),
      http.request(method: 'GET', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text),
      http.request(method: 'GET', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text),
    ]);
    final binary = (parallel[0].body as SourceHttpBytesResponse).value;
    var binaryImmutable = false;
    try {
      binary.add(1);
    } catch (_) {
      binaryImmutable = true;
    }
    final status = await http.request(method: 'GET', url: Uri.parse('http://api.example.com/status'), responseKind: SourceHttpResponseKind.text);
    var decodeFailure = '';
    var invalidMethod = '';
    var invalidHeader = '';
    try {
      await http.request(method: 'GET', url: Uri.parse('http://api.example.com/bad-json'), responseKind: SourceHttpResponseKind.json);
    } on SourceHttpException catch (error) {
      decodeFailure = error.code;
    }
    final invalidInputs = <String>[];
    for (final method in ['query', 'Query', 'GET /']) {
      try {
        await http.request(method: method, url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text);
        invalidInputs.add('accepted');
      } on SourceHttpException catch (error) {
        invalidInputs.add(error.code);
      }
    }
    invalidMethod = invalidInputs.first;
    for (final timeout in [Duration.zero, Duration(microseconds: -1)]) {
      try {
        await http.request(method: 'GET', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text, timeout: timeout);
        invalidInputs.add('accepted');
      } on SourceHttpException catch (error) {
        invalidInputs.add(error.code);
      }
    }
    try {
      await http.request(method: 'GET', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text, headers: {'X-Large': 'x' * (256 * 1024)});
      invalidInputs.add('accepted');
    } on SourceHttpException catch (error) {
      invalidInputs.add(error.code);
    }
    try {
      await http.request(method: 'GET', url: Uri.parse('http://api.example.com/echo'), responseKind: SourceHttpResponseKind.text, headers: {'X-Test': 'unsafe\r\nCookie: leak'});
    } on SourceHttpException catch (error) {
      invalidHeader = error.code;
    }
    return SourceSearchResult(items: [SourceTitlePreview(id: SourceTitleId('fixture'), title: LocalizedText({LocaleTag.tryParse('en')!: '${data['title']} / $htmlTitle'}), cover: SourceCover(originalUrl: Uri.parse('http://images.example.net/cover.png')), status: LocalizedText({LocaleTag.tryParse('en')!: 'Ongoing'}))], nextContinuation: {'cookies': json.headers['set-cookie']!.length, 'status': status.status, 'parallel': parallel.length, 'decodeFailure': decodeFailure, 'invalidMethod': invalidMethod, 'invalidInputs': invalidInputs, 'invalidHeader': invalidHeader, 'binaryBytes': binary.length, 'binaryFirst': binary.first, 'binaryImmutable': binaryImmutable});
  }
}
''';

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}

/// Executes hostile author source through inspection and the real worker boundary.
Future<Map<String, Object?>> runHostileHttpScenario() => runInterpretedHttpScenario(hostile: true);

final class _RecordingHttpAuthority implements PluginHttpSession {
  _RecordingHttpAuthority(this.delegate);
  final PluginHttpSession delegate;
  int calls = 0;
  @override
  String get installationId => delegate.installationId;
  @override
  Future<PluginHttpOutcome> execute(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) {
    calls++;
    return delegate.execute(command, cancellationToken);
  }

  @override
  Future<void> stop() => delegate.stop();
}

const _hostileProvider = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    try {
      await __shingaHost('http.send', {
        'method': 'GET', 'url': 'http://api.example.com/json', 'responseKind': 'text',
        'followRedirects': true,
        'query': [], 'defaults': {}, 'headers': {}, 'timeoutMicros': null, 'body': null,
        'installationId': 'foreign',
      });
    } catch (_) {}
    return SourceSearchResult(items: []);
  }
}
''';
