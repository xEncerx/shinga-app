import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
