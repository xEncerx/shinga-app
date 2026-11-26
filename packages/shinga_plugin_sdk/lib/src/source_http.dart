import 'dart:collection';
import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart' show BoundedNativeGraph;
import 'package:plugin_protocol/plugin_values.dart' show NativeModelValidationError;

part 'source_http.g.dart';
part 'source_http.native_graph.g.dart';

/// One ordered field; repeated names remain distinct in query and form bodies.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpField {
  /// Creates a field without conflating repeated names with a map.
  const SourceHttpField(this.name, this.value);

  /// Field name before URL encoding.
  final String name;

  /// Field value before URL encoding.
  final String value;
}

/// Explicit response decoding; server content type never selects the API shape.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
enum SourceHttpResponseKind {
  /// Strict UTF-8 text.
  text,

  /// Bounded JSON, including JSON null.
  json,

  /// Owned bytes without base64 encoding.
  bytes,
}

/// An explicitly encoded request body.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
sealed class SourceHttpBody {
  /// Allows body variants to share the explicit encoding contract.
  const SourceHttpBody();

  /// Encodes text as UTF-8.
  factory SourceHttpBody.text(String value) = SourceHttpTextBody;

  /// Captures JSON so later caller mutations cannot change a request.
  factory SourceHttpBody.json(Object? value) = SourceHttpJsonBody;

  /// Encodes ordered, possibly repeated form fields.
  factory SourceHttpBody.form(List<SourceHttpField> fields) = SourceHttpFormBody;
}

/// A UTF-8 text request body.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpTextBody extends SourceHttpBody {
  /// Creates immutable text content.
  const SourceHttpTextBody(this.value);

  /// Text before UTF-8 encoding.
  final String value;
}

/// A deeply owned JSON request body.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpJsonBody extends SourceHttpBody {
  /// Owns the graph under the existing native ingress ceiling.
  SourceHttpJsonBody(Object? value) : value = _captureRequestJson(value);

  /// Immutable JSON content, including null.
  final Object? value;
}

Object? _captureRequestJson(Object? value) {
  try {
    return const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
    ).validateAndCopy(value);
  } on PluginProtocolException {
    throw SourceHttpException('http.invalid_request');
  }
}

/// An ordered form body whose fields cannot be changed by its caller.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpFormBody extends SourceHttpBody {
  /// Captures fields without losing repeated names.
  SourceHttpFormBody(List<SourceHttpField> fields) : fields = _captureFormFields(fields);

  /// Immutable fields before form encoding.
  final List<SourceHttpField> fields;
}

List<SourceHttpField> _captureFormFields(List<SourceHttpField> fields) {
  validateSourceHttpGraph(fields);
  return List.unmodifiable(fields);
}

/// Bounds capability input before creating an owned transport representation.
void validateSourceHttpGraph(Object? value) {
  try {
    const BoundedNativeGraph(
      maxBytes: PluginProtocolLimits.maxInputBytes,
    ).measure(value, visitSourceHttpNativeGraph);
  } on PluginProtocolException {
    throw SourceHttpException('http.invalid_request');
  }
}

/// A typed response body with no hidden content-type inference.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
sealed class SourceHttpResponseBody {
  /// Allows typed body variants without inferring server content type.
  const SourceHttpResponseBody();
}

/// Strictly decoded UTF-8 response text.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpTextResponse extends SourceHttpResponseBody {
  /// Creates immutable response text.
  const SourceHttpTextResponse(this.value);

  /// Decoded text.
  final String value;
}

/// Bounded, deeply immutable response JSON.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpJsonResponse extends SourceHttpResponseBody {
  /// Captures JSON through the HTTP-specific graph defenses.
  SourceHttpJsonResponse._(this.value);

  /// Decoded JSON, including null.
  final Object? value;
}

/// Owned response bytes, not storage JSON or base64.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpBytesResponse extends SourceHttpResponseBody {
  /// Exposes an immutable view of the worker-owned bytes.
  SourceHttpBytesResponse._(List<int> value) : value = UnmodifiableListView(value);

  /// Decoded body bytes.
  final List<int> value;
}

/// An ordinary HTTP status, final accepted URL, repeated headers and typed body.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpResponse {
  SourceHttpResponse._(this.status, this.finalUrl, this.headers, this.body);

  /// Status, including ordinary 4xx and 5xx responses.
  final int status;

  /// Final accepted URL after manual redirects.
  final Uri finalUrl;

  /// Lowercase header names with every repeated value, including Set-Cookie.
  final Map<String, List<String>> headers;

  /// Body decoded only according to the requested response kind.
  final SourceHttpResponseBody body;
}

/// A closed safe HTTP failure; no native exception or credential is exposed.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceHttpException implements Exception {
  /// Creates an exception only for a host-approved safe code.
  SourceHttpException(this.code) {
    if (!PluginHttpErrorCode.values.any((error) => error.id == code)) {
      throw NativeModelValidationError('Unknown HTTP failure code');
    }
  }

  /// Safe code which can be used without parsing an exception message.
  final String code;

  @override
  String toString() => 'SourceHttpException($code)';
}

/// The host-owned HTTP capability; it has no cookies, cache or automatic retry.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
abstract interface class SourceHttp {
  /// Executes a request under live host-owned installation grants.
  ///
  /// Captures `query` and `headers` at invocation, before asynchronous dispatch.
  /// `method` must be an uppercase HTTP token; generic methods such as QUERY may
  /// carry a `body`. `url` is an absolute HTTP(S) destination whose existing
  /// query is retained before appending the ordered, possibly repeated `query`.
  /// Request `headers` override local and global defaults case-insensitively.
  /// `responseKind` alone selects decoding, never the server content type.
  ///
  /// Set `followRedirects` to false to receive status, headers and body without
  /// interpreting Location. Manual follow-ups are independently checked;
  /// cookies remain author-managed. A positive `timeout` can shorten the wait;
  /// omission adds no smaller default deadline.
  ///
  /// Invalid methods, nonpositive timeouts and oversized ingress fail with
  /// `http.invalid_request` before native dispatch.
  Future<SourceHttpResponse> request({
    required String method,
    required Uri url,
    required SourceHttpResponseKind responseKind,
    bool followRedirects = true,
    List<SourceHttpField> query = const [],
    Map<String, String> headers = const {},
    SourceHttpBody? body,
    Duration? timeout,
  });

  /// Returns immutable local defaults without modifying this capability.
  SourceHttp withDefaults({required Map<String, String> headers});
}

/// Owns native request payloads and decodes replies at the private SDK boundary.
abstract final class SourceHttpCodec {
  /// Captures and validates a native payload without carrying host authority.
  static Map<String, Object?> encode({
    required String method,
    required Uri url,
    required SourceHttpResponseKind responseKind,
    required bool followRedirects,
    required List<SourceHttpField> query,
    required Map<String, String> defaults,
    required Map<String, String> headers,
    required SourceHttpBody? body,
    required Duration? timeout,
  }) {
    if (!isPluginHttpMethod(method) || (timeout != null && timeout <= Duration.zero)) {
      throw SourceHttpException('http.invalid_request');
    }
    validateSourceHttpGraph([
      method,
      url,
      responseKind,
      query,
      defaults,
      headers,
      body,
      timeout?.inMicroseconds,
    ]);
    final payload = <String, Object?>{
      'method': method,
      'url': url.toString(),
      'responseKind': responseKind.name,
      'followRedirects': followRedirects,
      'query': [
        for (final field in query) [field.name, field.value],
      ],
      'defaults': defaults,
      'headers': Map<String, String>.of(headers),
      'timeoutMicros': timeout?.inMicroseconds,
      'body': switch (body) {
        null => null,
        SourceHttpTextBody(:final value) => {'kind': 'text', 'value': value},
        SourceHttpJsonBody(:final value) => {'kind': 'json', 'value': value},
        SourceHttpFormBody(:final fields) => {
          'kind': 'form',
          'value': [
            for (final field in fields) [field.name, field.value],
          ],
        },
      },
    };
    try {
      const BoundedJsonCodec(
        maxBytes: PluginProtocolLimits.maxInputBytes,
        hardMaxBytes: PluginProtocolLimits.maxInputBytes,
      ).measure(payload);
    } on PluginProtocolException {
      throw SourceHttpException('http.invalid_request');
    }
    return payload;
  }

  /// Creates typed response data from an already bounded, host-owned reply.
  static SourceHttpResponse decode(Map<Object?, Object?> data, SourceHttpResponseKind kind) {
    final code = data['code'];
    if (code is String) throw SourceHttpException(code);
    final headers = data['headers']! as Map<Object?, Object?>;
    return SourceHttpResponse._(
      data['status']! as int,
      Uri.parse(data['finalUrl']! as String),
      Map<String, List<String>>.unmodifiable({
        for (final entry in headers.entries)
          entry.key! as String: List<String>.unmodifiable(
            (entry.value! as List<Object?>).cast<String>(),
          ),
      }),
      switch (kind) {
        SourceHttpResponseKind.text => SourceHttpTextResponse(data['body']! as String),
        SourceHttpResponseKind.json => SourceHttpJsonResponse._(data['body']),
        SourceHttpResponseKind.bytes => SourceHttpBytesResponse._(
          (data['body']! as List<Object?>).cast<int>(),
        ),
      },
    );
  }
}
