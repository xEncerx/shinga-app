import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:test/test.dart';

void main() {
  test('native redirect choice is explicit and malformed controls are terminal', () {
    expect(runHttpRedirectControlIngressScenario(), {
      'accepted': [true, false],
      'rejectedShapes': 9,
      'code': 'host_call.protocol_invalid',
    });
  });
  test('HTTP ingress accounts for escaped aggregate payload and correlation framing', () {
    expect(runHttpIngressBoundaryScenario(), {
      'payloadBytes': 262064,
      'framedBytes': 262144,
      'oneOver': 'host_call.payload_invalid',
    });
  });
  test('native HTTP controls reject forged identity, cycles and oversized ingress terminally', () {
    expect(
      () => PluginHttpCommand.fromNative({..._payload(), 'installationId': 'forged'}),
      throwsA(isA<PluginProtocolException>()),
    );
    final cycle = <Object?>[];
    cycle.add(cycle);
    expect(
      () => PluginHttpCommand.fromNative({..._payload(), 'query': cycle}),
      throwsA(isA<PluginProtocolException>()),
    );
    expect(
      () => PluginHttpCommand.fromNative({
        ..._payload(),
        'body': {'kind': 'text', 'value': 'x' * (256 * 1024)},
      }),
      throwsA(isA<PluginProtocolException>()),
    );
    expect(
      () => PluginHttpCommand.fromNative({
        ..._payload(),
        'headers': {'X': Object()},
      }),
      throwsA(isA<PluginProtocolException>()),
    );
  });

  test('uppercase generic methods include QUERY and custom tokens but never normalize', () {
    for (final method in ['QUERY', 'CUSTOM-METHOD', 'GET', 'M-123']) {
      final command =
          PluginHttpCommand.fromNative({..._payload(), 'method': method}) as PluginHttpRequest;
      expect(command.method, method);
    }
    for (final method in ['query', 'Get', '', 'GET\r\nHost:', 'GET /']) {
      final command =
          PluginHttpCommand.fromNative({..._payload(), 'method': method}) as PluginHttpRejected;
      expect(command.error, PluginHttpErrorCode.invalidRequest);
    }
  });

  test('command owns its nested query, headers, defaults and JSON payload', () {
    final query = <Object?>[
      <Object?>['tag', 'one'],
      <Object?>['tag', 'two'],
    ];
    final defaults = <String, Object?>{'Authorization': 'local'};
    final body = <String, Object?>{
      'nested': <Object?>[1, null],
    };
    final raw = {
      ..._payload(),
      'query': query,
      'defaults': defaults,
      'body': {'kind': 'json', 'value': body},
    };
    final command = PluginHttpCommand.fromNative(raw) as PluginHttpRequest;
    query.clear();
    defaults.clear();
    body.clear();
    raw.clear();
    expect(command.query, [
      ['tag', 'one'],
      ['tag', 'two'],
    ]);
    expect(command.defaults, {'Authorization': 'local'});
    expect(command.body, {
      'nested': [1, null],
    });
    expect(command.query.clear, throwsUnsupportedError);
    expect(command.defaults.clear, throwsUnsupportedError);
  });

  test(
    'binary reply transfers the exact eight MiB body independently of storage budgets',
    () async {
      final input = Uint8List(PluginHttpLimits.bodyBytes)
        ..[0] = 17
        ..[PluginHttpLimits.bodyBytes - 1] = 93;
      final result = PluginHttpSuccess(
        status: 200,
        finalUrl: Uri.parse('https://api.example.com/final'),
        headers: {
          'set-cookie': ['a=1', 'b=2'],
        },
        body: input,
        responseKind: 'bytes',
      );
      input[0] = 0;
      final port = ReceivePort();
      port.sendPort.send(PluginHttpReply('invocation', 1, result));
      final reply = await port.first as PluginHttpReply;
      final decoded = reply.decode();
      final bytes = decoded['body']! as Uint8List;
      expect(bytes.length, PluginHttpLimits.bodyBytes);
      expect((bytes.first, bytes.last), (17, 93));
      expect(decoded['headers'], {
        'set-cookie': ['a=1', 'b=2'],
      });
      expect(
        () => PluginHttpSuccess(
          status: 200,
          finalUrl: Uri.parse('https://api.example.com'),
          headers: {},
          body: Uint8List(PluginHttpLimits.bodyBytes + 1),
          responseKind: 'bytes',
        ),
        throwsA(isA<PluginProtocolException>()),
      );
    },
  );

  test('HTTP response header aggregate includes repeated values at exact and one-over bounds', () {
    PluginHttpSuccess response(int length) => PluginHttpSuccess(
      status: 200,
      finalUrl: Uri.parse('https://api.example.com'),
      headers: {
        'x': ['a' * length],
      },
      body: Uint8List(0),
      responseKind: 'bytes',
    );
    expect(response(PluginHttpLimits.headerBytes - 5), isA<PluginHttpSuccess>());
    expect(
      () => response(PluginHttpLimits.headerBytes - 4),
      throwsA(isA<PluginProtocolException>()),
    );
  });
}

Map<String, Object?> _payload() => {
  'method': 'GET',
  'url': 'https://api.example.com/',
  'responseKind': 'text',
  'followRedirects': true,
  'query': <Object?>[],
  'defaults': <String, String>{},
  'headers': <String, String>{},
  'timeoutMicros': null,
  'body': null,
};

/// Exercises HTTP's own framed ingress boundary independently of storage.
Map<String, Object?> runHttpIngressBoundaryScenario() {
  // 65 conservative frame bytes + JSON "i" (3), callId 1 (1),
  // and JSON "http.send" (11), independently of the production calculator.
  const framing = 80;
  final base = {
    ..._payload(),
    'query': [
      ['q', 'z' * 1024],
    ],
    'headers': {'X-Pad': 'é\n' * 1024},
    'body': {
      'kind': 'form',
      'value': [
        for (var index = 0; index < 4; index++) ['p$index', 'x' * (60 * 1024)],
        ['last', ''],
      ],
    },
  };
  final emptyBytes = utf8.encode(jsonEncode(base)).length;
  final fill = PluginProtocolLimits.maxInputBytes - framing - emptyBytes;
  Map<String, Object?> payload(int extra) => {
    ...base,
    'body': {
      'kind': 'form',
      'value': [
        for (var index = 0; index < 4; index++) ['p$index', 'x' * (60 * 1024)],
        ['last', 'x' * (fill + extra)],
      ],
    },
  };
  final exact = payload(0);
  final over = payload(1);
  final bytes = utf8.encode(jsonEncode(exact)).length;
  if (bytes != 262064 || utf8.encode(jsonEncode(over)).length != bytes + 1) {
    throw StateError('HTTP fixture aggregate measurement differs');
  }
  PluginHttpCommand.fromNative(exact).requireCallResources('i', 1);
  // Both payloads are individually admissible; only correlation framing causes
  // the second failure, and no individual field exceeds the ingress limit.
  final command = PluginHttpCommand.fromNative(over);
  String? code;
  try {
    command.requireCallResources('i', 1);
  } on PluginProtocolException catch (error) {
    code = error.code;
  }
  if (code != 'host_call.payload_invalid') {
    throw StateError('One-over HTTP framing was not terminally rejected');
  }
  return {'payloadBytes': bytes, 'framedBytes': bytes + framing, 'oneOver': code};
}

/// Defends the closed explicit redirect control without an old-shape fallback.
Map<String, Object?> runHttpRedirectControlIngressScenario() {
  final accepted = [
    for (final flag in [true, false])
      (PluginHttpCommand.fromNative({..._payload(), 'followRedirects': flag}) as PluginHttpRequest)
          .followRedirects,
  ];
  final invalid = [
    for (final value in [null, 0, 1, 'true', 'false', <Object?>[], <String, Object?>{}])
      {..._payload(), 'followRedirects': value},
    _payload()..remove('followRedirects'),
    {..._payload(), 'followRedirect': true},
  ];
  var rejected = 0;
  for (final payload in invalid) {
    try {
      PluginHttpCommand.fromNative(payload);
    } on PluginProtocolException catch (error) {
      if (error.code != 'host_call.protocol_invalid') rethrow;
      rejected++;
    }
  }
  if (accepted.length != 2 || !accepted[0] || accepted[1] || rejected != 9) {
    throw StateError('Native redirect choice was not closed and explicit');
  }
  return {'accepted': accepted, 'rejectedShapes': rejected, 'code': 'host_call.protocol_invalid'};
}
