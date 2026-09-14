import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  const wire = PluginWireProtocolV1();

  group('PluginWireProtocolV1', () {
    test('matches the independently written request and response goldens', () {
      final request = PluginInvocationRequestV1(
        invocationId: 'invoke-1',
        pluginId: 'example.source',
        pluginVersion: '1.2.3',
        pluginApiVersion: 1,
        method: 'search',
        params: const {'query': 'manga'},
      );
      final encodedRequest = jsonEncode(wire.encodeInvocationRequest(request));
      final encodedResponse = jsonEncode(
        wire.encodeInvocationResponse(
          PluginInvocationResponse.success(const {'items': <Object>[]}),
        ),
      );

      expect(
        encodedRequest,
        '{"version":1,"invocationId":"invoke-1","pluginId":"example.source",'
        '"pluginVersion":"1.2.3","pluginApiVersion":1,"method":"search",'
        '"params":{"query":"manga"}}',
      );
      expect(encodedResponse, '{"version":1,"result":{"items":[]}}');
    });

    test('encodes and decodes exactly seven explicit error category strings', () {
      const cases = <PluginErrorCategory, String>{
        PluginErrorCategory.pluginException: 'pluginException',
        PluginErrorCategory.protocolViolation: 'protocolViolation',
        PluginErrorCategory.hostDenied: 'hostDenied',
        PluginErrorCategory.timeout: 'timeout',
        PluginErrorCategory.executionLimit: 'executionLimit',
        PluginErrorCategory.cancelled: 'cancelled',
        PluginErrorCategory.engineFailure: 'engineFailure',
      };

      for (final entry in cases.entries) {
        final encoded = wire.encodeInvocationResponse(
          PluginInvocationResponse.failure(
            PluginError(category: entry.key, code: 'fixture.failure'),
          ),
        );
        expect((encoded['error']! as Map<String, Object?>)['category'], entry.value);
        expect(wire.decodeInvocationResponse(encoded).error?.category, entry.key);
      }
      expect(
        () => wire.decodeInvocationResponse(const {
          'version': 1,
          'error': {'category': 'futureCategory', 'code': 'fixture.failure'},
        }),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'error.category.invalid',
          ),
        ),
      );
    });

    test('accepts an exact 262144-byte request and rejects one byte over', () {
      final exactParams = _paramsForRequestBytes(262144);
      final exact = PluginInvocationRequestV1(
        invocationId: 'invoke-1',
        pluginId: 'example.source',
        pluginVersion: '1.0.0',
        pluginApiVersion: 1,
        method: 'search',
        params: exactParams,
      );
      expect(jsonEncode(exact.toJson()).length, 262144);

      final oneOver = [...exactParams];
      oneOver[oneOver.length - 1] = '${oneOver.last}a';
      expect(
        () => PluginInvocationRequestV1(
          invocationId: 'invoke-1',
          pluginId: 'example.source',
          pluginVersion: '1.0.0',
          pluginApiVersion: 1,
          method: 'search',
          params: oneOver,
        ),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.serialized_too_large',
          ),
        ),
      );
    });

    test('owns nested request data after one boundary construction', () {
      final nested = <String, Object?>{
        'items': <Object?>[
          <String, Object?>{'id': 'before'},
        ],
      };
      final request = PluginInvocationRequestV1(
        invocationId: 'invoke-1',
        pluginId: 'example.source',
        pluginVersion: '1.0.0',
        pluginApiVersion: 1,
        method: 'search',
        params: nested,
      );
      (nested['items']! as List<Object?>).clear();

      expect(request.params, {
        'items': [
          {'id': 'before'},
        ],
      });
      expect(
        () => (request.params! as Map<String, Object?>)['late'] = true,
        throwsUnsupportedError,
      );
    });

    test('rejects malformed or open envelopes', () {
      for (final value in <Object?>[
        null,
        const {'version': 1},
        const {
          'version': 1,
          'result': null,
          'error': {'category': 'engineFailure', 'code': 'engine.failure'},
        },
        const {'version': 2, 'result': null},
      ]) {
        expect(() => wire.decodeInvocationResponse(value), throwsA(isA<PluginProtocolException>()));
      }
    });
  });

  test('built-in registry resolves only frozen wire v1', () {
    final registry = PluginWireProtocolRegistry.builtIn();

    expect(registry.supportedVersions, {1});
    expect(registry.protocolForVersion(1), isA<PluginWireProtocolV1>());
    expect(registry.protocolForVersion(2), isNull);
  });
}

List<Object?> _paramsForRequestBytes(int targetBytes) {
  const base = <String, Object?>{
    'version': 1,
    'invocationId': 'invoke-1',
    'pluginId': 'example.source',
    'pluginVersion': '1.0.0',
    'pluginApiVersion': 1,
    'method': 'search',
    'params': <Object?>[],
  };
  final emptyBytes = utf8.encode(jsonEncode(base)).length;
  final chunk = (targetBytes - emptyBytes - 20) ~/ 5;
  final result = <Object?>[for (var index = 0; index < 5; index += 1) 'a' * chunk];
  final document = <String, Object?>{...base, 'params': result};
  final missing = targetBytes - utf8.encode(jsonEncode(document)).length;
  result[result.length - 1] = '${result.last}${'a' * missing}';
  return result;
}
