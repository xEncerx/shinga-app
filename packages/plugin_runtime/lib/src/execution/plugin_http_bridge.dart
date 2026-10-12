part of 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';

/// An owned native HTTP command; authority is never carried in its payload.
sealed class PluginHttpCommand {
  /// Retains captured ingress accounting for command variants.
  const PluginHttpCommand(this._resources);

  final _JsonResources _resources;

  /// Selected exact-profile operation.
  PluginHostOperation get operation => PluginHostOperation.httpSend;

  /// Captures ingress before evaluating catchable HTTP syntax failures.
  static PluginHttpCommand fromNative(Object? payload) {
    const keys = {
      'method',
      'url',
      'responseKind',
      'followRedirects',
      'query',
      'defaults',
      'headers',
      'timeoutMicros',
      'body',
    };
    if (payload is! Map<Object?, Object?> ||
        payload.length != keys.length ||
        !payload.keys.every(keys.contains)) {
      throw const PluginProtocolException('host_call.protocol_invalid');
    }
    final captured = const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
    ).capture(payload);
    final resources = (
      serializedBytes: captured.serializedBytes,
      nodes: captured.nodes,
      maxContainerDepth: captured.maxContainerDepth,
    );
    final value = captured.value! as Map<Object?, Object?>;
    final followRedirects = value['followRedirects'];
    if (value.length != keys.length ||
        !value.keys.every(keys.contains) ||
        followRedirects is! bool) {
      throw const PluginProtocolException('host_call.protocol_invalid');
    }
    try {
      final method = value['method'];
      final url = value['url'];
      final kind = value['responseKind'];
      final timeout = value['timeoutMicros'];
      if (method is! String ||
          !isPluginHttpMethod(method) ||
          url is! String ||
          kind is! String ||
          !const {'text', 'json', 'bytes'}.contains(kind) ||
          (timeout != null && (timeout is! int || timeout <= 0))) {
        return PluginHttpRejected._(resources, PluginHttpErrorCode.invalidRequest);
      }
      final uri = Uri.tryParse(url);
      if (uri == null) {
        return PluginHttpRejected._(resources, PluginHttpErrorCode.invalidRequest);
      }
      final query = _httpFields(value['query']);
      final headers = _httpHeaders(value['headers']);
      final defaults = _httpHeaders(value['defaults']);
      final body = value['body'];
      String? bodyKind;
      Object? bodyValue;
      if (body != null) {
        if (body is! Map<Object?, Object?> ||
            body.length != 2 ||
            !body.containsKey('kind') ||
            !body.containsKey('value')) {
          throw const FormatException();
        }
        final kindValue = body['kind'];
        if (kindValue is! String) {
          throw const FormatException();
        }
        bodyKind = kindValue;
        bodyValue = body['value'];
        switch (bodyKind) {
          case 'text':
            if (bodyValue is! String) {
              throw const FormatException();
            }
          case 'json':
            break;
          case 'form':
            bodyValue = _httpFields(bodyValue);
          default:
            throw const FormatException();
        }
      }
      return PluginHttpRequest._(
        resources,
        method,
        uri,
        kind,
        followRedirects,
        query,
        defaults,
        headers,
        bodyKind,
        bodyValue,
        timeout == null ? null : Duration(microseconds: timeout as int),
      );
    } on FormatException {
      return PluginHttpRejected._(resources, PluginHttpErrorCode.invalidRequest);
    }
  }

  /// Enforces the unchanged aggregate native ingress including correlation framing.
  void requireCallResources(String invocationId, int callId) {
    final bytes =
        PluginHostBridgeProtocol._callFrameBytes +
        _storageJsonBytes(invocationId) +
        _storageJsonBytes(callId) +
        _storageJsonBytes(operation.id) +
        _resources.serializedBytes;
    if (bytes > PluginProtocolLimits.maxInputBytes ||
        _resources.nodes + 5 > PluginProtocolLimits.maxJsonNodes ||
        _resources.maxContainerDepth + 1 > PluginProtocolLimits.maxJsonDepth) {
      throw const PluginProtocolException('host_call.payload_invalid');
    }
  }
}

/// A catchable syntax rejection after terminal ingress checks have succeeded.
final class PluginHttpRejected extends PluginHttpCommand {
  const PluginHttpRejected._(super._resources, this.error);

  /// Closed HTTP failure.
  final PluginHttpErrorCode error;
}

/// Owned HTTP input, independent of any native HTTP client.
final class PluginHttpRequest extends PluginHttpCommand {
  const PluginHttpRequest._(
    super._resources,
    this.method,
    this.url,
    this.responseKind,
    this.followRedirects,
    this.query,
    this.defaults,
    this.headers,
    this.bodyKind,
    this.body,
    this.timeout,
  );

  /// Generic uppercase HTTP token, never silently normalized.
  final String method;

  /// Requested URL before additional query fields.
  final Uri url;

  /// Explicit text, JSON or bytes decoding.
  final String responseKind;

  /// Explicit host redirect choice; false leaves Location uninterpreted.
  final bool followRedirects;

  /// Ordered repeated query fields.
  final List<List<String>> query;

  /// Owned local header defaults.
  final Map<String, String> defaults;

  /// Owned per-request headers.
  final Map<String, String> headers;

  /// Explicit text, JSON or form encoding, or no body.
  final String? bodyKind;

  /// Owned body data corresponding to [bodyKind].
  final Object? body;

  /// Optional shorter request timeout without an implicit default.
  final Duration? timeout;
}

List<List<String>> _httpFields(Object? input) {
  if (input is! List<Object?>) {
    throw const FormatException();
  }
  return List.unmodifiable(
    input.map((field) {
      if (field is! List<Object?> ||
          field.length != 2 ||
          field[0] is! String ||
          field[1] is! String) {
        throw const FormatException();
      }
      return List<String>.unmodifiable(field.cast<String>());
    }),
  );
}

Map<String, String> _httpHeaders(Object? input) {
  if (input is! Map<Object?, Object?>) {
    throw const FormatException();
  }
  final output = <String, String>{};
  for (final entry in input.entries) {
    if (entry.key is! String || entry.value is! String) {
      throw const FormatException();
    }
    output[entry.key! as String] = entry.value! as String;
  }
  return Map.unmodifiable(output);
}

/// HTTP outcomes use their own binary body budget, not storage JSON framing.
sealed class PluginHttpOutcome {
  /// Allows closed HTTP outcomes without exposing native transport objects.
  const PluginHttpOutcome();
}

/// A closed HTTP failure without native diagnostic details.
final class PluginHttpFailure extends PluginHttpOutcome {
  /// Carries a safe catchable failure.
  const PluginHttpFailure(this.error);

  /// Author-observable safe code.
  final PluginHttpErrorCode error;
}

/// A bounded response with owned bytes and repeated headers.
final class PluginHttpSuccess extends PluginHttpOutcome {
  /// Captures response ownership and validates explicit decoding before delivery.
  factory PluginHttpSuccess({
    required int status,
    required Uri finalUrl,
    required Map<String, List<String>> headers,
    required Uint8List body,
    required String responseKind,
  }) {
    if (body.length > PluginHttpLimits.bodyBytes ||
        status < 100 ||
        status > 599 ||
        !const {'text', 'json', 'bytes'}.contains(responseKind)) {
      throw const PluginProtocolException('host_call.response_invalid');
    }
    var headerBytes = 0;
    for (final entry in headers.entries) {
      for (final value in entry.value) {
        headerBytes +=
            PluginHostBridgeProtocol.utf8Bytes(entry.key) +
            PluginHostBridgeProtocol.utf8Bytes(value) +
            4;
        if (headerBytes > PluginHttpLimits.headerBytes) {
          throw const PluginProtocolException('host_call.response_invalid');
        }
      }
    }
    final Object? value;
    if (responseKind == 'bytes') {
      value = Uint8List.fromList(body).asUnmodifiableView();
    } else {
      final text = utf8.decode(body, allowMalformed: false);
      value = responseKind == 'json' ? decodePluginHttpJson(text) : text;
    }
    return PluginHttpSuccess._(
      status,
      finalUrl.toString(),
      Map.unmodifiable({
        for (final entry in headers.entries) entry.key: List<String>.unmodifiable(entry.value),
      }),
      value,
      responseKind,
      body.length,
    );
  }

  const PluginHttpSuccess._(
    this.status,
    this.finalUrl,
    this.headers,
    this._value,
    this.responseKind,
    this.bodyBytes,
  );

  /// Ordinary HTTP status, including 4xx and 5xx.
  final int status;

  /// Final accepted URL.
  final String finalUrl;

  /// Owned repeated response headers.
  final Map<String, List<String>> headers;

  final Object? _value;

  /// Explicit response decoding kind.
  final String responseKind;

  /// Body size checked at construction, never caller-provided metrics.
  final int bodyBytes;
}

/// Correlated HTTP reply with a transferable binary body.
final class PluginHttpReply {
  /// Transfers the owned body without JSON/base64 expansion.
  PluginHttpReply(this.invocationId, this.callId, PluginHttpOutcome outcome)
    : error = outcome is PluginHttpFailure ? outcome.error : null,
      status = outcome is PluginHttpSuccess ? outcome.status : null,
      finalUrl = outcome is PluginHttpSuccess ? outcome.finalUrl : null,
      headers = outcome is PluginHttpSuccess ? outcome.headers : null,
      responseKind = outcome is PluginHttpSuccess ? outcome.responseKind : null,
      _value = outcome is PluginHttpSuccess && outcome.responseKind != 'bytes'
          ? outcome._value
          : null,
      _body = outcome is PluginHttpSuccess && outcome.responseKind == 'bytes'
          ? TransferableTypedData.fromList([outcome._value! as Uint8List])
          : null;

  /// Invocation owning this reply.
  final String invocationId;

  /// Call owning this reply.
  final int callId;

  /// Closed failure, when present.
  final PluginHttpErrorCode? error;

  /// Status for a successful HTTP exchange.
  final int? status;

  /// Final accepted URL.
  final String? finalUrl;

  /// Repeated response headers.
  final Map<String, List<String>>? headers;

  /// Explicit response kind.
  final String? responseKind;

  final TransferableTypedData? _body;
  final Object? _value;

  /// Materializes bytes exactly once inside the owning worker.
  Map<String, Object?> decode() {
    if (error != null) return {'code': error!.id};
    final body = responseKind == 'bytes' ? _body!.materialize().asUint8List() : _value;
    return {'status': status, 'finalUrl': finalUrl, 'headers': headers, 'body': body};
  }
}
