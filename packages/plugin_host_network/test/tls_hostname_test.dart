import 'dart:io';
import 'dart:isolate';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  final previous = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previous);
  test('checked direct connection verifies the logical TLS hostname, not pinned IP', () async {
    expect(await runTlsHostnameScenario(), {
      'status': 200,
      'mismatch': 'http.transport_failed',
      'requests': 1,
      'host': 'api.example.com',
      'resolved': ['api.example.com', 'other.example.com'],
      'checkedConnections': 2,
    });
  });
}

/// Performs real TLS with a test-only CA; no production certificate bypass exists.
Future<Map<String, Object?>> runTlsHostnameScenario() async {
  final package = await Isolate.resolvePackageUri(
    Uri.parse('package:plugin_host_network/plugin_host_network.dart'),
  );
  if (package == null) {
    throw StateError('TLS fixture package is unavailable');
  }
  final certificate = await File.fromUri(
    package.resolve('../test/fixtures/http_cert.pem'),
  ).readAsBytes();
  final key = await File.fromUri(package.resolve('../test/fixtures/http_key.pem')).readAsBytes();
  // This modifies only the disposable test isolate's trust, never app composition.
  SecurityContext.defaultContext.setTrustedCertificatesBytes(certificate);
  final context = SecurityContext()
    ..useCertificateChainBytes(certificate)
    ..usePrivateKeyBytes(key);
  final server = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context);
  var requests = 0;
  var serverHandshakeErrors = 0;
  String? host;
  server.listen(
    (request) async {
      requests++;
      host = request.headers.host;
      request.response.write('verified');
      await request.response.close();
    },
    onError: (Object _) {
      serverHandshakeErrors++;
    },
  );
  final resolved = <String>[];
  var connections = 0;
  final service = PluginNetworkService(
    resolver: (host) async {
      resolved.add(host);
      return [InternetAddress('8.8.8.8')];
    },
    connector: (checked, port) {
      if (checked.address != '8.8.8.8' || port != 443) {
        throw StateError('TLS connector did not receive the checked destination');
      }
      connections++;
      return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
    },
  );
  final hosts = [NetworkHostPattern.tryParse('*.example.com')!];
  final session = service.bindInstallation('a' * 32, requestedHosts: hosts, grantedHosts: hosts);
  try {
    final success = await session.execute(_request('api.example.com'), null);
    final mismatch = await session.execute(_request('other.example.com'), null);
    if (success is! PluginHttpSuccess ||
        success.status != 200 ||
        mismatch is! PluginHttpFailure ||
        mismatch.error.id != 'http.transport_failed' ||
        requests != 1 ||
        host != 'api.example.com' ||
        connections != 2 ||
        serverHandshakeErrors > 1) {
      throw StateError('TLS hostname boundary failed');
    }
    return {
      'status': success.status,
      'mismatch': mismatch.error.id,
      'requests': requests,
      'host': host,
      'resolved': resolved,
      'checkedConnections': connections,
    };
  } finally {
    await service.dispose();
    await server.close(force: true);
    await service.deferredCleanup;
  }
}

PluginHttpCommand _request(String host) => PluginHttpCommand.fromNative({
  'method': 'GET',
  'url': 'https://$host/',
  'responseKind': 'text',
  'followRedirects': true,
  'query': <Object?>[],
  'defaults': <String, String>{},
  'headers': <String, String>{},
  'timeoutMicros': null,
  'body': null,
});

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}
