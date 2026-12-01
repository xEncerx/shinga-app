import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart' show PluginHttpReply;
import 'package:shinga/core/network/proxy_http_overrides.dart';
import 'package:system_proxy_reader/system_proxy_reader.dart';

void main() {
  test('authenticates to an HTTP proxy without embedding credentials in the route', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final seen = <String?>[];
    final expected = 'Basic ${base64Encode(utf8.encode('user:p@ss'))}';
    proxy.listen((request) async {
      final auth = request.headers.value(HttpHeaders.proxyAuthorizationHeader);
      seen.add(auth);
      if (auth != expected) {
        request.response.statusCode = HttpStatus.proxyAuthenticationRequired;
        request.response.headers.set(
          HttpHeaders.proxyAuthenticateHeader,
          'Basic realm="fixture"',
        );
      }
      await request.response.close();
    });
    final policy = ProxyHttpOverrides(const SystemProxySettings())
      ..useCustom('http://user:p%40ss@127.0.0.1:${proxy.port}');
    final client = policy.createHttpClient(null);
    try {
      final request = await client.getUrl(Uri.parse('http://example.com/'));
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, HttpStatus.ok);
      expect(seen, contains(expected));
    } finally {
      client.close(force: true);
      await proxy.close(force: true);
    }
  });

  test('existing client adopts changed credentials at the same proxy', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = <String>[];
    final agents = <String?>[];
    proxy.listen((request) async {
      final auth = request.headers.value(HttpHeaders.proxyAuthorizationHeader);
      if (auth == null) {
        request.response.statusCode = HttpStatus.proxyAuthenticationRequired;
        request.response.headers.set(HttpHeaders.proxyAuthenticateHeader, 'Basic realm="fixture"');
      } else {
        accepted.add(auth);
        agents.add(request.headers.value(HttpHeaders.userAgentHeader));
      }
      await request.response.close();
    });
    final policy = ProxyHttpOverrides(const SystemProxySettings())
      ..useCustom('http://old:one@127.0.0.1:${proxy.port}');
    final client = policy.createHttpClient(null)..userAgent = 'fixture';
    Future<void> fetch() async {
      final request = await client.getUrl(Uri.parse('http://example.com/'));
      final response = await request.close();
      expect(response.statusCode, HttpStatus.ok);
      await response.drain<void>();
    }

    try {
      await fetch();
      policy.useCustom('http://new:two@127.0.0.1:${proxy.port}');
      await fetch();
      expect(accepted, [
        'Basic ${base64Encode(utf8.encode('old:one'))}',
        'Basic ${base64Encode(utf8.encode('new:two'))}',
      ]);
      expect(agents, ['fixture', 'fixture']);
    } finally {
      client.close(force: true);
      await proxy.close(force: true);
    }
  });

  test('admitted proxy challenge retains its original credentials after a change', () async {
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final nextProxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    nextProxy.listen((request) => request.response.close());
    final challenged = Completer<void>();
    final release = Completer<void>();
    final expected = 'Basic ${base64Encode(utf8.encode('old:secret'))}';
    proxy.listen((request) async {
      if (request.headers.value(HttpHeaders.proxyAuthorizationHeader) != expected) {
        if (!challenged.isCompleted) challenged.complete();
        await release.future;
        request.response.statusCode = HttpStatus.proxyAuthenticationRequired;
        request.response.headers.set(HttpHeaders.proxyAuthenticateHeader, 'Basic realm="fixture"');
      }
      await request.response.close();
    });
    final policy = ProxyHttpOverrides(const SystemProxySettings())
      ..useCustom('http://old:secret@127.0.0.1:${proxy.port}');
    final client = policy.createHttpClient(null);
    try {
      final request = await client.getUrl(Uri.parse('http://example.com/'));
      final result = request.close();
      await challenged.future;
      policy.useCustom('http://127.0.0.1:${nextProxy.port}');
      final nextRequest = await client.getUrl(Uri.parse('http://example.com/'));
      final nextResponse = await nextRequest.close();
      await nextResponse.drain<void>();
      release.complete();
      final response = await result.timeout(const Duration(seconds: 5));
      expect(response.statusCode, HttpStatus.ok);
      await response.drain<void>();
    } finally {
      client.close(force: true);
      await proxy.close(force: true);
      await nextProxy.close(force: true);
    }
  });

  test('HTTPS CONNECT authenticates and verifies the origin certificate', () async {
    final certificate = await File('packages/plugin_host_network/test/fixtures/http_cert.pem')
        .readAsBytes();
    final key = await File('packages/plugin_host_network/test/fixtures/http_key.pem').readAsBytes();
    final serverContext = SecurityContext()
      ..useCertificateChainBytes(certificate)
      ..usePrivateKeyBytes(key);
    final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, serverContext);
    server.listen((request) async {
      request.response.write('ok');
      await request.response.close();
    }, onError: (Object _) {});
    final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final expected = 'Basic ${base64Encode(utf8.encode('user:pass'))}';
    proxy.listen((request) async {
      if (request.headers.value(HttpHeaders.proxyAuthorizationHeader) != expected) {
        request.response.statusCode = HttpStatus.proxyAuthenticationRequired;
        request.response.headers.set(HttpHeaders.proxyAuthenticateHeader, 'Basic realm="fixture"');
        await request.response.close();
        return;
      }
      final socket = await request.response.detachSocket(writeHeaders: false);
      final upstream = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
      socket
        ..add(ascii.encode('HTTP/1.1 200 Connection Established\r\n\r\n'))
        ..listen(
          upstream.add,
          onDone: upstream.destroy,
          onError: (Object _) => upstream.destroy(),
        );
      upstream.listen(socket.add, onDone: socket.destroy, onError: (Object _) => socket.destroy());
    });
    final policy = ProxyHttpOverrides(const SystemProxySettings())
      ..useCustom('http://user:pass@127.0.0.1:${proxy.port}');
    final trusted = SecurityContext()..setTrustedCertificatesBytes(certificate);
    final client = policy.createHttpClient(trusted);
    try {
      final request = await client.getUrl(Uri.parse('https://api.example.com/'));
      final response = await request.close();
      expect(await utf8.decoder.bind(response).join(), 'ok');
      await expectLater(() async {
        final mismatch = await client.getUrl(Uri.parse('https://other.example.com/'));
        await mismatch.close();
      }, throwsA(isA<HandshakeException>()));
    } finally {
      client.close(force: true);
      await proxy.close(force: true);
      await server.close(force: true);
    }
  });

  for (final password in ['pass', 'wrong']) {
    test('plugin HTTPS proxy challenge with $password credentials', () async {
      final certificate = await File('packages/plugin_host_network/test/fixtures/http_cert.pem')
          .readAsBytes();
      final key = await File('packages/plugin_host_network/test/fixtures/http_key.pem')
          .readAsBytes();
      final context = SecurityContext()
        ..useCertificateChainBytes(certificate)
        ..usePrivateKeyBytes(key);
      final origin = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
      var originRequests = 0;
      origin.listen((request) async {
        originRequests++;
        request.response.write('through authenticated tunnel');
        await request.response.close();
      }, onError: (Object _) {});
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sockets = <Socket>[];
      final seen = <String?>[];
      final expected = 'Basic ${base64Encode(utf8.encode('user:pass'))}';
      proxy.listen((request) async {
        expect(request.method, 'CONNECT');
        final authorization = request.headers.value(HttpHeaders.proxyAuthorizationHeader);
        seen.add(authorization);
        if (authorization != expected) {
          request.response
            ..statusCode = HttpStatus.proxyAuthenticationRequired
            ..contentLength = 0
            ..persistentConnection = false;
          request.response.headers.set(
            HttpHeaders.proxyAuthenticateHeader,
            'Basic realm="fixture"',
          );
          await request.response.close();
          return;
        }
        final socket = await request.response.detachSocket(writeHeaders: false);
        sockets.add(socket);
        final upstream = await Socket.connect(InternetAddress.loopbackIPv4, origin.port);
        sockets.add(upstream);
        socket
          ..add(ascii.encode('HTTP/1.1 200 Connection Established\r\n\r\n'))
          ..listen(
            upstream.add,
            onDone: upstream.destroy,
            onError: (Object _) => upstream.destroy(),
          );
        upstream.listen(
          socket.add,
          onDone: socket.destroy,
          onError: (Object _) => socket.destroy(),
        );
      });
      final trusted = SecurityContext()..setTrustedCertificatesBytes(certificate);
      final policy = ProxyHttpOverrides(const SystemProxySettings())
        ..useCustom('http://user:$password@127.0.0.1:${proxy.port}');
      var directConnections = 0;
      final service = PluginNetworkService(
        resolver: (_) async {
          directConnections++;
          return [InternetAddress.loopbackIPv4];
        },
      );
      final host = NetworkHostPattern.tryParse('api.example.com')!;
      final session = service.bindInstallation(
        'a' * 32,
        requestedHosts: [host],
        grantedHosts: [host],
      );
      PluginHttpCommand command(String host) => PluginHttpCommand.fromNative({
        'method': 'GET',
        'url': 'https://$host/',
        'responseKind': 'text',
        'followRedirects': true,
        'query': <Object?>[],
        'defaults': <String, String>{},
        'headers': <String, String>{},
        'timeoutMicros': 5000000,
        'body': null,
      });
      try {
        await HttpOverrides.runZoned(() async {
          final denied = await session.execute(command('other.example.com'), null);
          expect((denied as PluginHttpFailure).error, PluginHttpErrorCode.denied);
          expect(seen, isEmpty);
          final result = await session.execute(command('api.example.com'), null);
          if (password == 'pass') {
            expect(result, isA<PluginHttpSuccess>());
            final success = result as PluginHttpSuccess;
            expect(success.status, HttpStatus.ok);
            expect(
              PluginHttpReply('fixture', 1, success).decode()['body'],
              'through authenticated tunnel',
            );
            expect(originRequests, 1);
          } else {
            expect(result, isA<PluginHttpFailure>());
            expect((result as PluginHttpFailure).error, PluginHttpErrorCode.transportFailed);
            expect(originRequests, 0);
          }
        }, createHttpClient: (_) => policy.createHttpClient(trusted));
        expect(seen, [null, 'Basic ${base64Encode(utf8.encode('user:$password'))}']);
        expect(directConnections, 0);
      } finally {
        await service.dispose();
        for (final socket in sockets) {
          socket.destroy();
        }
        await proxy.close(force: true);
        await origin.close(force: true);
        await service.deferredCleanup;
      }
    });
  }

  test('custom proxy routing does not expose credentials and can be changed', () {
    final policy = ProxyHttpOverrides(const SystemProxySettings());
    final destination = Uri.parse('https://example.com/');
    policy.useCustom('http://user:p%40ss@[::1]:8080');
    expect(policy.findProxy(destination), 'PROXY [::1]:8080');
    policy.useCustom('http://proxy.example:80');
    expect(policy.findProxy(destination), 'PROXY proxy.example:80');
    policy.useDirect();
    expect(policy.findProxy(destination), 'DIRECT');
    policy.useSystem(
      const SystemProxySettings(
        proxy: 'http=proxy.example:3128',
        proxyBypass: '<local>;*.example.com',
      ),
    );
    expect(policy.findProxy(Uri.parse('http://host.example.com')), 'DIRECT');
    expect(policy.findProxy(Uri.parse('http://other.test')), 'PROXY proxy.example:3128');
  });

  test('unsupported or malformed custom proxies are rejected', () {
    for (final value in [
      'https://proxy.example:443',
      'socks5://proxy.example:1080',
      'http://proxy.example',
      'http://proxy.example:123/path',
      'http://user@proxy.example:80',
    ]) {
      expect(() => ProxyHttpOverrides.validateCustom(value), throwsFormatException);
    }
  });
}
