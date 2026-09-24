import 'dart:collection';
import 'dart:convert';

import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  const wire = PluginWireProtocolV1();

  group('PluginWireProtocolV1', () {
    test('matches the independently written request and response goldens', () {
      const request = _FixtureInvocationRequest(
        invocationId: 'invoke-1',
        pluginId: 'example.source',
        pluginVersion: '1.2.3',
        pluginApiVersion: 1,
        method: 'search',
        params: {'query': 'manga'},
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
      final exact = _FixtureInvocationRequest(
        invocationId: 'invoke-1',
        pluginId: 'example.source',
        pluginVersion: '1.0.0',
        pluginApiVersion: 1,
        method: 'search',
        params: exactParams,
      );
      expect(jsonEncode(wire.encodeInvocationRequest(exact)).length, 262144);

      final oneOver = [...exactParams];
      oneOver[oneOver.length - 1] = '${oneOver.last}a';
      expect(
        () => wire.encodeInvocationRequest(
          _FixtureInvocationRequest(
            invocationId: 'invoke-1',
            pluginId: 'example.source',
            pluginVersion: '1.0.0',
            pluginApiVersion: 1,
            method: 'search',
            params: oneOver,
          ),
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

    test('request and response reject changing list or map cardinality without copying graphs', () {
      final request = _FixtureInvocationRequest(
        invocationId: 'invoke-1',
        pluginId: 'example.source',
        pluginVersion: '1.0.0',
        pluginApiVersion: 1,
        method: 'search',
        params: _ChangingCardinalityList(),
      );

      expect(
        () => wire.encodeInvocationRequest(request),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.collection_mutated',
          ),
        ),
      );
      expect(
        () => wire.encodeInvocationResponse(
          PluginInvocationResponse.success(_ChangingCardinalityList()),
        ),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.collection_mutated',
          ),
        ),
      );
      expect(
        () => wire.encodeInvocationRequest(
          _FixtureInvocationRequest(
            invocationId: 'invoke-1',
            pluginId: 'example.source',
            pluginVersion: '1.0.0',
            pluginApiVersion: 1,
            method: 'search',
            params: _ChangingCardinalityMap(),
          ),
        ),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.collection_mutated',
          ),
        ),
      );
      expect(
        () => wire.encodeInvocationResponse(
          PluginInvocationResponse.success(_ChangingCardinalityMap()),
        ),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.collection_mutated',
          ),
        ),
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

  test('copying a lazy JSON value cannot retain a second-pass mutation', () {
    final copied = const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
    ).validateAndCopy(_ChangingList());

    expect(copied, ['before']);
  });

  test('built-in registry resolves only frozen wire v1', () {
    final registry = PluginWireProtocolRegistry.builtIn();

    expect(registry.supportedVersions, {1});
    expect(registry.protocolForVersion(1), isA<PluginWireProtocolV1>());
    expect(registry.protocolForVersion(2), isNull);
  });
}

final class _FixtureInvocationRequest implements PluginInvocationRequest {
  const _FixtureInvocationRequest({
    required this.invocationId,
    required this.pluginId,
    required this.pluginVersion,
    required this.pluginApiVersion,
    required this.method,
    required this.params,
  });

  @override
  final String invocationId;

  @override
  final String pluginId;

  @override
  final String pluginVersion;

  @override
  final int pluginApiVersion;

  @override
  final String method;

  @override
  final Object? params;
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

final class _ChangingList extends ListBase<Object?> {
  var _reads = 0;

  @override
  int get length => 1;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    _reads += 1;
    return _reads == 1 ? 'before' : 'late';
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingCardinalityList extends ListBase<Object?> {
  var _expanded = false;

  @override
  int get length => _expanded ? 2 : 1;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index == 0) {
      _expanded = true;
      return 'first';
    }
    if (index == 1) return 'second';
    throw RangeError.index(index, this);
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingCardinalityMap extends MapBase<Object?, Object?> {
  var _expanded = false;

  @override
  int get length => _expanded ? 2 : 1;

  @override
  Iterable<Object?> get keys => _expanded ? const ['first', 'second'] : const ['first'];

  @override
  Object? operator [](Object? key) {
    if (key == 'first') {
      _expanded = true;
      return 'first';
    }
    if (key == 'second') return 'second';
    return null;
  }

  @override
  void operator []=(Object? key, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }

  @override
  void clear() => throw UnsupportedError('fixed test fixture');

  @override
  Object? remove(Object? key) => throw UnsupportedError('fixed test fixture');
}
