import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart' show PluginHttpReply;
import 'package:test/test.dart';

void main() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test('user base headers update a live session and reject duplicate names', () async {
    final values = <String?>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      values.add(request.headers.value('x-base'));
      await request.response.close();
    });
    final service = _fixtureService(server);
    final session = _session(service);
    try {
      service.replaceUserHeaders([const MapEntry('X-Base', 'first')]);
      await session.execute(_command(), null);
      service.replaceUserHeaders([const MapEntry('x-base', 'second')]);
      await session.execute(_command(), null);
      await session.execute(_command(headers: {'X-Base': 'request'}), null);
      expect(values, ['first', 'second', 'request']);
      expect(
        () => PluginNetworkService.validateUserHeaders([
          const MapEntry('X-Base', 'one'),
          const MapEntry('x-base', 'two'),
        ]),
        throwsA(isA<PluginNetworkException>()),
      );
    } finally {
      await service.dispose();
      await server.close(force: true);
    }
  });

  test('native TLS may settle after logical cancellation without hanging disposal', () async {
    expect(await runNativeTlsOwnershipScenario(), {
      'logical': 'http.cancelled',
      'retainedBeforePeerClose': 1,
      'disposePrompt': true,
      'cleanupDeferred': true,
      'afterPeerClose': 0,
    });
  });

  test('global 128 ceiling counts cancelled physical work across old installations', () async {
    final entered = Completer<void>();
    final release = Completer<List<InternetAddress>>();
    var resolutions = 0;
    final service = PluginNetworkService(
      resolver: (_) {
        if (++resolutions == PluginNetworkService.maxOutstanding) entered.complete();
        return release.future;
      },
    );
    final session = _session(service);
    final cancellation = PluginCancellationController();
    final pending = [
      for (var index = 0; index < PluginNetworkService.maxOutstanding; index++)
        session.execute(_command(), cancellation.token),
    ];
    var replacementEffects = 0;
    final replacement = PluginNetworkService(
      resolver: (_) {
        replacementEffects++;
        return Future.value(<InternetAddress>[]);
      },
    );
    final next = _session(replacement);
    try {
      expect(PluginNetworkService.maxOutstanding, 128);
      await entered.future;
      expect(service.outstandingRequests, 128);
      cancellation.cancel();
      expect(await Future.wait(pending), everyElement(_failure(PluginHttpErrorCode.cancelled)));
      await service.dispose();
      expect(await next.execute(_command(), null), _failure(PluginHttpErrorCode.resourceLimit));
      expect(replacementEffects, 0);
      release.complete([InternetAddress('8.8.8.8')]);
      await service.deferredCleanup;
      expect(service.outstandingRequests, 0);
      expect(await session.execute(_command(), null), _failure(PluginHttpErrorCode.stopped));
      expect(await next.execute(_command(), null), _failure(PluginHttpErrorCode.unsafeAddress));
      expect(replacementEffects, 1);
    } finally {
      if (!release.isCompleted) release.complete([]);
      await service.dispose();
      await service.deferredCleanup;
      await replacement.dispose();
    }
  });

  test('requested permission and approval are independent and wildcards exclude apex', () {
    final wildcard = NetworkHostPattern.tryParse('*.example.com')!;
    expect(PluginNetworkPolicy.matches(wildcard, 'a.b.EXAMPLE.com'), isTrue);
    for (final host in ['example.com', 'notexample.com', 'example.com.evil']) {
      expect(PluginNetworkPolicy.matches(wildcard, host), isFalse);
    }
    expect(
      () => PluginNetworkPolicy.requireGrant(Uri.parse('https://api.example.com'), [wildcard], []),
      throwsA(isA<PluginNetworkException>()),
    );
    for (final url in [
      'file:///tmp/secret',
      'http://user:pass@example.com',
      'http://example.com./',
      'http://example.com:0/',
    ]) {
      expect(
        () => PluginNetworkPolicy.requireUrl(Uri.parse(url)),
        throwsA(isA<PluginNetworkException>()),
      );
    }
  });

  test('direct public address checks reject aliases, reserved and mixed DNS results', () async {
    for (final address in [
      '0.0.0.0',
      '10.0.0.1',
      '127.0.0.1',
      '169.254.169.254',
      '100.64.0.1',
      '172.31.0.1',
      '192.168.1.1',
      '192.0.2.1',
      '198.18.0.1',
      '198.51.100.1',
      '203.0.113.1',
      '224.0.0.1',
      '255.255.255.255',
      '::1',
      '::',
      'fe80::1',
      'fc00::1',
      '::ffff:127.0.0.1',
      '2001:db8::1',
      '2002:7f00:1::',
    ]) {
      expect(
        PluginNetworkPolicy.isPublicAddress(InternetAddress(address)),
        isFalse,
        reason: address,
      );
    }
    expect(PluginNetworkPolicy.isPublicAddress(InternetAddress('8.8.8.8')), isTrue);
    expect(PluginNetworkPolicy.isPublicAddress(InternetAddress('2606:4700:4700::1111')), isTrue);
    var connected = false;
    final service = PluginNetworkService(
      resolver: (_) async => [InternetAddress('8.8.8.8'), InternetAddress.loopbackIPv4],
      connector: (_, _) {
        connected = true;
        throw StateError('Must not connect');
      },
    );
    final session = _session(service);
    expect(await session.execute(_command(), null), _failure(PluginHttpErrorCode.unsafeAddress));
    expect(connected, isFalse);
    await service.dispose();
  });

  test('QUERY redirects preserve payload except 303 and final URL is accepted hop', () async {
    final seen = <(String, String)>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      seen.add((request.method, await utf8.decoder.bind(request).join()));
      if (request.uri.path != '/final') {
        request.response.statusCode = int.parse(request.uri.path.substring(1));
        request.response.headers.set('location', '/final');
      } else {
        request.response.write('done');
      }
      await request.response.close();
    });
    final service = _fixtureService(server);
    final session = _session(service);
    try {
      for (final status in [301, 302, 303, 307, 308]) {
        seen.clear();
        final outcome = await session.execute(
          _command(method: 'QUERY', path: '/$status', body: {'kind': 'text', 'value': 'payload'}),
          null,
        );
        expect(outcome, isA<PluginHttpSuccess>());
        expect((outcome as PluginHttpSuccess).finalUrl, 'http://api.example.com/final');
        expect(seen, [
          ('QUERY', 'payload'),
          (status == 303 ? 'GET' : 'QUERY', status == 303 ? '' : 'payload'),
        ]);
      }
      seen.clear();
      await session.execute(
        _command(method: 'POST', path: '/302', body: {'kind': 'text', 'value': 'post'}),
        null,
      );
      expect(seen, [('POST', 'post'), ('GET', '')]);
    } finally {
      await service.dispose();
      await server.close(force: true);
    }
  });

  test(
    'manual cookies, immutable defaults and cross-origin stripping never replay credentials',
    () async {
      final observed = <Map<String, String?>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        observed.add({
          'cookie': request.headers.value('cookie'),
          'authorization': request.headers.value('authorization'),
          'x-local': request.headers.value('x-local'),
          'user-agent': request.headers.value('user-agent'),
        });
        if (request.uri.path == '/redirect') {
          request.response.statusCode = 307;
          request.response.headers.set('location', 'http://other.example.com/final');
        } else {
          request.response.headers.add('set-cookie', 'a=1');
          request.response.headers.add('set-cookie', 'b=2');
          request.response.write('ok');
        }
        await request.response.close();
      });
      final service = _fixtureService(server);
      final hosts = [NetworkHostPattern.tryParse('*.example.com')!];
      final session = service.bindInstallation(
        'a' * 32,
        requestedHosts: hosts,
        grantedHosts: hosts,
      );
      try {
        final first = await session.execute(_command(), null) as PluginHttpSuccess;
        expect(first.headers['set-cookie'], ['a=1', 'b=2']);
        await session.execute(_command(), null);
        await session.execute(
          _command(
            path: '/redirect',
            defaults: {
              'Authorization': 'default',
              'Cookie': 'explicit=1',
              'X-Local': 'default',
              'User-Agent': 'local',
            },
            headers: {'authorization': 'request', 'X-Local': 'request'},
          ),
          null,
        );
        expect(observed[0]['cookie'], isNull);
        expect(observed[1]['cookie'], isNull);
        expect(observed[2], {
          'cookie': 'explicit=1',
          'authorization': 'request',
          'x-local': 'request',
          'user-agent': 'local',
        });
        expect(observed[3], {
          'cookie': null,
          'authorization': null,
          'x-local': null,
          'user-agent': 'local',
        });
        for (final headers in [
          {'Host': 'evil'},
          {'Content-Length': '7'},
          {'X-Test': 'injected\r\nCookie: evil'},
          {'Connection': 'upgrade'},
        ]) {
          expect(
            await session.execute(_command(headers: headers), null),
            _failure(PluginHttpErrorCode.invalidHeaders),
          );
        }
        expect(observed.length, 4);
      } finally {
        await service.dispose();
        await server.close(force: true);
      }
    },
  );

  test(
    'response budgets include exact body, compressed expansion and explicit JSON graph',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final size = request.uri.path == '/exact'
            ? PluginHttpLimits.bodyBytes
            : PluginHttpLimits.bodyBytes + 1;
        if (request.uri.path == '/gzip') {
          request.response.headers.set('content-encoding', 'gzip');
          request.response.add(gzip.encode(List<int>.filled(size, 97)));
        } else if (request.uri.path == '/json') {
          request.response.write('null');
        } else if (request.uri.path == '/invalid') {
          request.response.write('not json');
        } else {
          request.response.add(List<int>.filled(size, 97));
        }
        await request.response.close();
      });
      final service = _fixtureService(server);
      final session = _session(service);
      try {
        final exact = await session.execute(_command(path: '/exact', kind: 'bytes'), null);
        expect((exact as PluginHttpSuccess).bodyBytes, PluginHttpLimits.bodyBytes);
        expect(
          await session.execute(_command(path: '/over', kind: 'bytes'), null),
          _failure(PluginHttpErrorCode.responseTooLarge),
        );
        expect(
          await session.execute(_command(path: '/gzip', kind: 'bytes'), null),
          _failure(PluginHttpErrorCode.responseTooLarge),
        );
        expect(
          await session.execute(_command(path: '/json', kind: 'json'), null),
          isA<PluginHttpSuccess>(),
        );
        expect(
          await session.execute(_command(path: '/invalid', kind: 'json'), null),
          _failure(PluginHttpErrorCode.decodeFailed),
        );
      } finally {
        await service.dispose();
        await server.close(force: true);
      }
    },
  );

  test(
    'cancelled DNS retains physical ownership through settlement and leaves siblings alive',
    () async {
      final entered = Completer<void>();
      final release = Completer<List<InternetAddress>>();
      var calls = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.write('ok');
        await request.response.close();
      });
      final service = PluginNetworkService(
        resolver: (_) {
          if (++calls == 1) {
            entered.complete();
            return release.future;
          }
          return Future.value([InternetAddress('8.8.8.8')]);
        },
        connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
      );
      final session = _session(service);
      final cancel = PluginCancellationController();
      try {
        var settled = false;
        final pending = session.execute(_command(), cancel.token).then((outcome) {
          settled = true;
          return outcome;
        });
        await entered.future;
        cancel.cancel();
        expect(await session.execute(_command(), null), isA<PluginHttpSuccess>());
        var stopped = false;
        final stopping = session.stop().then((_) => stopped = true);
        await Future<void>.delayed(Duration.zero);
        expect(settled, isTrue);
        expect(stopped, isTrue);
        expect(service.outstandingRequests, 1);
        release.complete([InternetAddress('8.8.8.8')]);
        expect(await pending, _failure(PluginHttpErrorCode.cancelled));
        await stopping;
        expect(await session.execute(_command(), null), _failure(PluginHttpErrorCode.stopped));
      } finally {
        if (!release.isCompleted) release.complete([]);
        await service.dispose();
        await service.deferredCleanup;
        await server.close(force: true);
      }
    },
  );

  test('live revocation denies old captured authority and reinstall never inherits it', () async {
    final service = PluginNetworkService();
    final old = _session(service)..replaceGrants([]);
    expect(await old.execute(_command(), null), _failure(PluginHttpErrorCode.denied));
    await old.stop();
    final next = service.bindInstallation(
      'b' * 32,
      requestedHosts: [NetworkHostPattern.tryParse('api.example.com')!],
      grantedHosts: [],
    );
    expect(await next.execute(_command(), null), _failure(PluginHttpErrorCode.denied));
    expect(await old.execute(_command(), null), _failure(PluginHttpErrorCode.stopped));
    await service.dispose();
  });

  test('global HttpOverrides trusted proxy resolves origin without direct DNS', () async {
    expect(await runTrustedProxyScenario(), {
      'body': 'proxy',
      'target': 'http://api.example.com/',
      'originDns': 0,
      'requests': 1,
    });
  });

  test('existing session follows changed routing without replacing its identity', () async {
    Future<HttpServer> server(String body) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.write(body);
        await request.response.close();
      });
      return server;
    }

    final a = await server('a');
    final b = await server('b');
    final direct = await server('direct');
    final previous = HttpOverrides.current;
    final overrides = _MutableProxyOverrides(a.port);
    HttpOverrides.global = overrides;
    final service = PluginNetworkService(
      resolver: (_) async => [InternetAddress('8.8.8.8')],
      connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, direct.port),
    );
    final session = _session(service);
    Future<String> fetch() async {
      final result = await session.execute(_command(), null);
      if (result is! PluginHttpSuccess) throw StateError('Request failed');
      return PluginHttpReply('fixture', 1, result).decode()['body']! as String;
    }

    try {
      expect(await fetch(), 'a');
      overrides.port = b.port;
      expect(await fetch(), 'b');
      overrides.port = null;
      expect(await fetch(), 'direct');
    } finally {
      await service.dispose();
      HttpOverrides.global = previous;
      await a.close(force: true);
      await b.close(force: true);
      await direct.close(force: true);
      await service.deferredCleanup;
    }
  });
}

PluginHttpCommand _command({
  String method = 'GET',
  String scheme = 'http',
  String path = '/',
  String kind = 'text',
  Object? body,
  Map<String, String> defaults = const {},
  Map<String, String> headers = const {},
  int? timeoutMicros,
}) => PluginHttpCommand.fromNative({
  'method': method,
  'url': '$scheme://api.example.com$path',
  'responseKind': kind,
  'followRedirects': true,
  'query': <Object?>[],
  'defaults': defaults,
  'headers': headers,
  'timeoutMicros': timeoutMicros,
  'body': body,
});
PluginNetworkService _fixtureService(HttpServer server) => PluginNetworkService(
  resolver: (_) async => [InternetAddress('8.8.8.8')],
  connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
);
PluginNetworkSession _session(PluginNetworkService service) {
  final hosts = [NetworkHostPattern.tryParse('api.example.com')!];
  return service.bindInstallation('a' * 32, requestedHosts: hosts, grantedHosts: hosts);
}

Matcher _failure(PluginHttpErrorCode code) =>
    isA<PluginHttpFailure>().having((outcome) => outcome.error, 'safe error', code);

final class _ProxyOverrides extends HttpOverrides {
  _ProxyOverrides(this.port);
  final int port;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = (_) => 'PROXY 127.0.0.1:$port';
}

final class _MutableProxyOverrides extends HttpOverrides {
  _MutableProxyOverrides(this.port);
  int? port;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (_) => port == null ? 'DIRECT' : 'PROXY 127.0.0.1:$port';
}

/// Observes actual HTTP routed through a trusted host override without origin DNS.
Future<Map<String, Object?>> runTrustedProxyScenario() async {
  final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final seen = Completer<String>();
  var requests = 0;
  var originDns = 0;
  proxy.listen((request) async {
    requests++;
    seen.complete(request.uri.toString());
    request.response.write('proxy');
    await request.response.close();
  });
  final previous = HttpOverrides.current;
  HttpOverrides.global = _ProxyOverrides(proxy.port);
  final service = PluginNetworkService(
    resolver: (_) {
      originDns++;
      throw StateError('Origin DNS must belong to trusted proxy');
    },
  );
  try {
    final result = await _session(service).execute(_command(), null);
    if (result is! PluginHttpSuccess) throw StateError('Trusted proxy failed');
    final body = PluginHttpReply('fixture', 1, result).decode()['body'];
    final target = await seen.future;
    if (body != 'proxy' || target != 'http://api.example.com/' || originDns != 0 || requests != 1) {
      throw StateError('Trusted proxy behavior differs from fixture expectations');
    }
    return {'body': body, 'target': target, 'originDns': originDns, 'requests': requests};
  } finally {
    await service.dispose();
    HttpOverrides.global = previous;
    await proxy.close(force: true);
    await service.deferredCleanup;
  }
}

/// Observes real native TLS ownership, including the approved deferred-abort case.
Future<Map<String, Object?>> runNativeTlsOwnershipScenario() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final handshake = Completer<Socket>();
  final peers = <Socket>[];
  server.listen((peer) {
    peers.add(peer);
    peer.listen((_) {
      if (!handshake.isCompleted) handshake.complete(peer);
    });
  });
  final service = PluginNetworkService(
    resolver: (_) async => [InternetAddress('8.8.8.8')],
    connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
  );
  final cancellation = PluginCancellationController();
  try {
    final operation = _session(service).execute(_command(scheme: 'https'), cancellation.token);
    final peer = await handshake.future.timeout(const Duration(seconds: 5));
    cancellation.cancel();
    final outcome = await operation;
    if (outcome is! PluginHttpFailure || outcome.error != PluginHttpErrorCode.cancelled) {
      throw StateError('Logical TLS cancellation failed');
    }
    await service.dispose().timeout(const Duration(seconds: 1));
    var cleaned = false;
    final cleanup = service.deferredCleanup.then((_) => cleaned = true);
    await Future<void>.delayed(Duration.zero);
    final retained = service.outstandingRequests;
    final deferred = !cleaned;
    if (retained != 1 || !deferred) {
      throw StateError('Native TLS ownership was released early');
    }
    peer.destroy();
    await cleanup.timeout(const Duration(seconds: 5));
    final remaining = service.outstandingRequests;
    if (remaining != 0) {
      throw StateError('Native TLS ownership did not settle');
    }
    return {
      'logical': outcome.error.id,
      'retainedBeforePeerClose': retained,
      'disposePrompt': true,
      'cleanupDeferred': deferred,
      'afterPeerClose': remaining,
    };
  } finally {
    for (final peer in peers) {
      peer.destroy();
    }
    await service.dispose();
    await server.close();
    await service.deferredCleanup;
  }
}

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}
