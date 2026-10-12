import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test('response headers accept exactly 64 KiB and reject one byte more', () async {
    expect(await runHeaderBoundaryScenario(), {
      'exactBytes': 65536,
      'oneOver': 'http.response_too_large',
    });
  });

  test('redirect limits, missing Location, denied hops and DNS rebinding fail closed', () async {
    expect(await runRedirectBoundaryScenario(), {
      'followed': 5,
      'requests': 6,
      'oneOver': 'http.redirect_failed',
      'missingLocation': 'http.redirect_failed',
      'denied': 'http.denied',
      'deniedRequests': 1,
      'rebound': 'http.unsafe_address',
      'dnsLookups': 2,
      'physicalConnections': 1,
      'ordinaryStatus': 503,
      'ordinaryRequests': 1,
    });
  });

  test('JSON graph and gzip budgets are enforced on actual response decoding', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      if (path.startsWith('/nodes')) {
        final count = path == '/nodes-exact' ? 99999 : 100000;
        request.response.write('[${List<String>.filled(count, 'null').join(',')}]');
      } else if (path.startsWith('/depth')) {
        final count = path == '/depth-exact' ? 33 : 34;
        request.response.write(
          '${List<String>.filled(count, '[').join()}0${List<String>.filled(count, ']').join()}',
        );
      } else if (path.startsWith('/gzip')) {
        final count = path == '/gzip-exact'
            ? PluginHttpLimits.bodyBytes
            : PluginHttpLimits.bodyBytes + 1;
        request.response.headers.set('content-encoding', 'gzip');
        request.response.add(gzip.encode(List<int>.filled(count, 97)));
      } else if (path == '/encoding') {
        request.response.headers.set('content-encoding', 'unknown');
        request.response.write('body');
      } else {
        request.response.add([255]);
      }
      await request.response.close();
    });
    final service = _service(server.port);
    final session = _session(service);
    try {
      for (final path in ['/nodes-exact', '/depth-exact']) {
        expect(
          await session.execute(_command(path: path, kind: 'json'), null),
          isA<PluginHttpSuccess>(),
        );
      }
      for (final path in ['/nodes-over', '/depth-over']) {
        expect(
          _code(await session.execute(_command(path: path, kind: 'json'), null)),
          'http.decode_failed',
        );
      }
      final gzip =
          await session.execute(_command(path: '/gzip-exact', kind: 'bytes'), null)
              as PluginHttpSuccess;
      expect(gzip.bodyBytes, PluginHttpLimits.bodyBytes);
      expect(
        _code(await session.execute(_command(path: '/gzip-over', kind: 'bytes'), null)),
        'http.response_too_large',
      );
      expect(_code(await session.execute(_command(path: '/encoding'), null)), 'http.decode_failed');
      expect(_code(await session.execute(_command(path: '/utf8'), null)), 'http.decode_failed');
    } finally {
      await service.dispose();
      await server.close(force: true);
      await service.deferredCleanup;
    }
  });

  test(
    'pre-dispatch cancellation has no effects; body timeout and cancellation leave siblings intact',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final bodyEntered = <String, Completer<void>>{
        '/timeout': Completer<void>(),
        '/cancel': Completer<void>(),
      };
      final release = Completer<void>();
      var requests = 0;
      var fixtureAborts = 0;
      server.listen((request) async {
        requests++;
        try {
          if (bodyEntered.containsKey(request.uri.path)) {
            request.response.write('first');
            await request.response.flush();
            bodyEntered[request.uri.path]!.complete();
            await release.future;
          } else {
            request.response.write('sibling');
          }
          await request.response.close();
        } on Object {
          fixtureAborts++;
        }
      });
      var resolutions = 0;
      final service = PluginNetworkService(
        resolver: (_) async {
          resolutions++;
          return [InternetAddress('8.8.8.8')];
        },
        connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
      );
      final session = _session(service);
      final cancelled = PluginCancellationController()..cancel();
      try {
        expect(_code(await session.execute(_command(), cancelled.token)), 'http.cancelled');
        expect(resolutions, 0);
        expect(requests, 0);
        expect(await session.execute(_command(), null), isA<PluginHttpSuccess>());
        final timed = session.execute(
          _command(path: '/timeout', timeout: const Duration(seconds: 1)),
          null,
        );
        await bodyEntered['/timeout']!.future;
        expect(_code(await timed), 'http.timeout');
        final cancellation = PluginCancellationController();
        final pending = session.execute(_command(path: '/cancel'), cancellation.token);
        await bodyEntered['/cancel']!.future;
        cancellation.cancel();
        expect(_code(await pending), 'http.cancelled');
        expect((await session.execute(_command(), null) as PluginHttpSuccess).status, 200);
        expect(requests, 4);
      } finally {
        release.complete();
        await service.dispose();
        await server.close(force: true);
        await service.deferredCleanup;
        expect(fixtureAborts, lessThanOrEqualTo(2));
      }
    },
  );

  test(
    'grant additions retain authorized work; revocation between hops aborts the next hop',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = 302;
        request.response.headers.set('location', 'http://other.example.com/final');
        await request.response.close();
      });
      final entered = Completer<void>();
      final release = Completer<List<InternetAddress>>();
      var resolutions = 0;
      final service = PluginNetworkService(
        resolver: (_) {
          if (++resolutions == 2) {
            entered.complete();
            return release.future;
          }
          return Future.value([InternetAddress('8.8.8.8')]);
        },
        connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
      );
      final all = [NetworkHostPattern.tryParse('*.example.com')!];
      final session = service.bindInstallation('a' * 32, requestedHosts: all, grantedHosts: all);
      try {
        final pending = session.execute(_command(), null);
        await entered.future;
        session.replaceGrants([...all, NetworkHostPattern.tryParse('unrelated.example.net')!]);
        var completed = false;
        unawaited(pending.then((_) => completed = true));
        await Future<void>.delayed(Duration.zero);
        expect(completed, isFalse);
        session.replaceGrants([NetworkHostPattern.tryParse('api.example.com')!]);
        expect(_code(await pending), 'http.denied');
        expect(requests, 1);
        expect(service.outstandingRequests, 1);
        release.complete([InternetAddress('8.8.8.8')]);
      } finally {
        if (!release.isCompleted) release.complete([]);
        await service.dispose();
        await service.deferredCleanup;
        await server.close(force: true);
      }
    },
  );
}

/// Exercises actual parsed header boundaries without HttpServer's implicit headers.
Future<Map<String, Object?>> runHeaderBoundaryScenario() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final peers = <Socket>[];
  var index = 0;
  server.listen((peer) {
    peers.add(peer);
    var sent = false;
    peer.listen((_) {
      if (sent) return;
      sent = true;
      final padding = PluginHttpLimits.headerBytes - 51 + index++;
      unawaited(_writeHeaders(peer, padding));
    });
  });
  final service = _service(server.port);
  final session = _session(service);
  try {
    final exact = await session.execute(_command(), null) as PluginHttpSuccess;
    var bytes = 0;
    exact.headers.forEach((name, values) {
      for (final value in values) {
        bytes += utf8.encode(name).length + utf8.encode(value).length + 4;
      }
    });
    final over = await session.execute(_command(), null);
    if (bytes != 65536 || _code(over) != 'http.response_too_large') {
      throw StateError('Header boundary violated');
    }
    return {'exactBytes': bytes, 'oneOver': _code(over)};
  } finally {
    await service.dispose();
    for (final peer in peers) {
      peer.destroy();
    }
    await server.close();
    await service.deferredCleanup;
  }
}

Future<void> _writeHeaders(Socket peer, int padding) async {
  try {
    peer.write(
      'HTTP/1.1 200 OK\r\nContent-Length: 1\r\nConnection: close\r\nX-Padding: ${'a' * padding}\r\n\r\nx',
    );
    await peer.flush();
    await peer.close();
  } on Object {
    peer.destroy();
  }
}

/// Exercises actual redirect, grant, rebinding and ordinary status behavior.
Future<Map<String, Object?>> runRedirectBoundaryScenario() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var requests = 0;
  server.listen((request) async {
    requests++;
    final path = request.uri.path;
    if (path.startsWith('/chain/')) {
      final index = int.parse(path.substring(7));
      final limit = int.parse(request.uri.queryParameters['limit']!);
      if (index < limit) {
        request.response.statusCode = 302;
        request.response.headers.set('location', '/chain/${index + 1}?limit=$limit');
      }
    } else if (path == '/denied') {
      request.response.statusCode = 307;
      request.response.headers.set('location', 'http://denied.example.net/final');
    } else if (path == '/missing') {
      request.response.statusCode = 302;
    } else if (path == '/rebind') {
      request.response.statusCode = 302;
      request.response.headers.set('location', '/final');
    } else if (path == '/status') {
      request.response.statusCode = 503;
    }
    request.response.write('body');
    await request.response.close();
  });
  final service = _service(server.port);
  final session = _session(service);
  try {
    final exact =
        await session.execute(_command(path: '/chain/0?limit=5'), null) as PluginHttpSuccess;
    final exactRequests = requests;
    final over = await session.execute(_command(path: '/chain/0?limit=6'), null);
    final missing = await session.execute(_command(path: '/missing'), null);
    final beforeDenied = requests;
    final denied = await session.execute(_command(path: '/denied'), null);
    final deniedRequests = requests - beforeDenied;
    var lookups = 0;
    var connections = 0;
    final reboundService = PluginNetworkService(
      resolver: (_) async => [
        if (++lookups == 1) InternetAddress('8.8.8.8') else InternetAddress.loopbackIPv4,
      ],
      connector: (_, _) {
        connections++;
        return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
      },
    );
    String rebound;
    try {
      rebound = _code(await _session(reboundService).execute(_command(path: '/rebind'), null));
    } finally {
      await reboundService.dispose();
      await reboundService.deferredCleanup;
    }
    final beforeStatus = requests;
    final status = await session.execute(_command(path: '/status'), null) as PluginHttpSuccess;
    final result = {
      'followed': int.parse(Uri.parse(exact.finalUrl).path.substring(7)),
      'requests': exactRequests,
      'oneOver': _code(over),
      'missingLocation': _code(missing),
      'denied': _code(denied),
      'deniedRequests': deniedRequests,
      'rebound': rebound,
      'dnsLookups': lookups,
      'physicalConnections': connections,
      'ordinaryStatus': status.status,
      'ordinaryRequests': requests - beforeStatus,
    };
    if (exactRequests != 6 ||
        _code(over) != 'http.redirect_failed' ||
        _code(missing) != 'http.redirect_failed' ||
        _code(denied) != 'http.denied' ||
        deniedRequests != 1 ||
        rebound != 'http.unsafe_address' ||
        lookups != 2 ||
        connections != 1 ||
        status.status != 503 ||
        requests - beforeStatus != 1) {
      throw StateError('Redirect or retry boundary violated: $result');
    }
    return result;
  } finally {
    await service.dispose();
    await server.close(force: true);
    await service.deferredCleanup;
  }
}

PluginNetworkService _service(int port) => PluginNetworkService(
  resolver: (_) async => [InternetAddress('8.8.8.8')],
  connector: (_, _) => Socket.startConnect(InternetAddress.loopbackIPv4, port),
);
PluginNetworkSession _session(PluginNetworkService service) {
  final hosts = [NetworkHostPattern.tryParse('api.example.com')!];
  return service.bindInstallation('a' * 32, requestedHosts: hosts, grantedHosts: hosts);
}

PluginHttpCommand _command({String path = '/', String kind = 'text', Duration? timeout}) =>
    PluginHttpCommand.fromNative({
      'method': 'GET',
      'url': 'http://api.example.com$path',
      'responseKind': kind,
      'followRedirects': true,
      'query': <Object?>[],
      'defaults': <String, String>{},
      'headers': <String, String>{},
      'timeoutMicros': timeout?.inMicroseconds,
      'body': null,
    });
String _code(PluginHttpOutcome outcome) =>
    outcome is PluginHttpFailure ? outcome.error.id : 'success';

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}
