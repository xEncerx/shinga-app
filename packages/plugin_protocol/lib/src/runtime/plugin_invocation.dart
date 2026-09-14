import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/runtime/bounded_json_codec.dart';
import 'package:plugin_protocol/src/runtime/internal/protocol_validation.dart';
import 'package:plugin_protocol/src/runtime/plugin_error.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';
import 'package:plugin_protocol/src/runtime/plugin_wire_contracts.dart';
import 'package:plugin_protocol/src/runtime/plugin_wire_protocol.dart';

/// A protocol-v1 request to execute one inspected plugin method.
@immutable
final class PluginInvocationRequestV1 implements PluginInvocationRequest {
  /// Creates and validates an invocation request.
  factory PluginInvocationRequestV1({
    required String invocationId,
    required String pluginId,
    required String pluginVersion,
    required int pluginApiVersion,
    required String method,
    required Object? params,
  }) {
    final envelope = _validatedRequestEnvelope(
      invocationId: invocationId,
      pluginId: pluginId,
      pluginVersion: pluginVersion,
      pluginApiVersion: pluginApiVersion,
      method: method,
      params: params,
    );
    return PluginInvocationRequestV1._(
      invocationId: invocationId,
      pluginId: pluginId,
      pluginVersion: pluginVersion,
      pluginApiVersion: pluginApiVersion,
      method: method,
      params: envelope['params'],
    );
  }

  const PluginInvocationRequestV1._({
    required this.invocationId,
    required this.pluginId,
    required this.pluginVersion,
    required this.pluginApiVersion,
    required this.method,
    required this.params,
  });

  factory PluginInvocationRequestV1._fromOwnedEnvelope(Map<String, Object?> envelope) {
    final invocationId = _string(envelope, 'invocationId');
    final pluginId = _string(envelope, 'pluginId');
    final pluginVersion = _string(envelope, 'pluginVersion');
    final pluginApiVersion = _integer(envelope, 'pluginApiVersion');
    final method = _string(envelope, 'method');
    _validateRequestFields(
      invocationId: invocationId,
      pluginId: pluginId,
      pluginVersion: pluginVersion,
      pluginApiVersion: pluginApiVersion,
      method: method,
    );
    return PluginInvocationRequestV1._(
      invocationId: invocationId,
      pluginId: pluginId,
      pluginVersion: pluginVersion,
      pluginApiVersion: pluginApiVersion,
      method: method,
      params: envelope['params'],
    );
  }

  /// The literal wire version permanently owned by this DTO.
  static const int wireVersion = 1;

  /// The caller-generated correlation identifier.
  @override
  final String invocationId;

  /// The inspected plugin identity.
  @override
  final String pluginId;

  /// The inspected plugin package version.
  @override
  final String pluginVersion;

  /// The exact dispatched Plugin API version.
  @override
  final int pluginApiVersion;

  /// The plugin method to execute.
  @override
  final String method;

  /// The deeply immutable bounded input value.
  @override
  final Object? params;

  /// Encodes this request as the versioned JSON envelope.
  Map<String, Object?> toJson() => <String, Object?>{
    'version': wireVersion,
    'invocationId': invocationId,
    'pluginId': pluginId,
    'pluginVersion': pluginVersion,
    'pluginApiVersion': pluginApiVersion,
    'method': method,
    'params': params,
  };
}

/// A protocol-v1 invocation response containing exactly one terminal outcome.
@immutable
final class PluginInvocationResponseV1 implements PluginInvocationResponse {
  const PluginInvocationResponseV1._({this.result, this.error});

  /// Creates a successful response from a bounded immutable [result].
  factory PluginInvocationResponseV1.success(Object? result) {
    final envelope = _validatedOutputEnvelope(<String, Object?>{
      'version': wireVersion,
      'result': result,
    });
    return PluginInvocationResponseV1._(result: envelope['result']);
  }

  /// Creates a failed response containing only a safe [error].
  factory PluginInvocationResponseV1.failure(PluginError error) {
    return PluginInvocationResponseV1._(error: error);
  }

  /// The literal wire version permanently owned by this DTO.
  static const int wireVersion = 1;

  /// The bounded result when [isSuccess] is true.
  @override
  final Object? result;

  /// The safe error when [isSuccess] is false.
  @override
  final PluginError? error;

  /// Whether this response is successful, including a successful `null` result.
  @override
  bool get isSuccess => error == null;

  /// Encodes this response as the versioned JSON envelope.
  Map<String, Object?> toJson() => error == null
      ? <String, Object?>{'version': wireVersion, 'result': result}
      : <String, Object?>{
          'version': wireVersion,
          'error': <String, Object?>{
            'category': _encodeErrorCategory(error!.category),
            'code': error!.code,
          },
        };
}

/// The frozen codec for internal wire protocol version 1.
final class PluginWireProtocolV1 implements PluginWireProtocol {
  /// Creates the stateless wire-v1 codec.
  const PluginWireProtocolV1();

  /// The literal version permanently owned by this codec.
  static const int wireVersion = 1;

  @override
  int get version => wireVersion;

  @override
  PluginInvocationRequestV1 decodeInvocationRequest(Object? value) {
    final map = _inputEnvelope(value, 'invocation.not_object');
    _expectFields(map, const {
      'version',
      'invocationId',
      'pluginId',
      'pluginVersion',
      'pluginApiVersion',
      'method',
      'params',
    });
    _version(map);
    return PluginInvocationRequestV1._fromOwnedEnvelope(map);
  }

  @override
  Map<String, Object?> encodeInvocationRequest(PluginInvocationRequest request) {
    return _validatedRequestEnvelope(
      invocationId: request.invocationId,
      pluginId: request.pluginId,
      pluginVersion: request.pluginVersion,
      pluginApiVersion: request.pluginApiVersion,
      method: request.method,
      params: request.params,
    );
  }

  @override
  PluginInvocationResponseV1 decodeInvocationResponse(Object? value) {
    final map = _outputEnvelope(value, 'invocation_response.not_object');
    _version(map);
    _expectOutcomeFields(map);
    if (map.containsKey('result')) {
      return PluginInvocationResponseV1._(result: map['result']);
    }
    return PluginInvocationResponseV1._(error: _error(map['error']));
  }

  @override
  Map<String, Object?> encodeInvocationResponse(PluginInvocationResponse response) {
    if (response.error case final error?) {
      return _validatedOutputEnvelope(<String, Object?>{
        'version': wireVersion,
        'error': <String, Object?>{
          'category': _encodeErrorCategory(error.category),
          'code': error.code,
        },
      });
    }
    return _validatedOutputEnvelope(<String, Object?>{
      'version': wireVersion,
      'result': response.result,
    });
  }

  @override
  PluginInvocationResponseV1 createInvocationFailure(PluginError error) {
    return PluginInvocationResponseV1.failure(error);
  }
}

Map<String, Object?> _validatedRequestEnvelope({
  required String invocationId,
  required String pluginId,
  required String pluginVersion,
  required int pluginApiVersion,
  required String method,
  required Object? params,
}) {
  _validateRequestFields(
    invocationId: invocationId,
    pluginId: pluginId,
    pluginVersion: pluginVersion,
    pluginApiVersion: pluginApiVersion,
    method: method,
  );
  return const BoundedJsonCodec(
        maxBytes: PluginProtocolLimits.maxInputBytes,
        hardMaxBytes: PluginProtocolLimits.maxInputBytes,
      ).validateAndCopy(<String, Object?>{
        'version': PluginWireProtocolV1.wireVersion,
        'invocationId': invocationId,
        'pluginId': pluginId,
        'pluginVersion': pluginVersion,
        'pluginApiVersion': pluginApiVersion,
        'method': method,
        'params': params,
      })!
      as Map<String, Object?>;
}

void _validateRequestFields({
  required String invocationId,
  required String pluginId,
  required String pluginVersion,
  required int pluginApiVersion,
  required String method,
}) {
  validateIdentifier(invocationId, 'invocation.id.invalid');
  validateIdentifier(pluginId, 'invocation.plugin_id.invalid', maxBytes: 253);
  validateIdentifier(pluginVersion, 'invocation.plugin_version.invalid');
  validateIdentifier(method, 'invocation.method.invalid');
  if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(method)) {
    throw const PluginProtocolException('invocation.method.invalid');
  }
  if (pluginApiVersion <= 0 || pluginApiVersion > PluginProtocolLimits.maxJsSafeInteger) {
    throw const PluginProtocolException('invocation.api_version.invalid');
  }
}

Map<String, Object?> _inputEnvelope(Object? value, String code) {
  final copy = const BoundedJsonCodec(
    maxBytes: PluginProtocolLimits.maxInputBytes,
    hardMaxBytes: PluginProtocolLimits.maxInputBytes,
  ).validateAndCopy(value);
  if (copy is! Map<String, Object?>) throw PluginProtocolException(code);
  return copy;
}

Map<String, Object?> _outputEnvelope(Object? value, String code) {
  final copy = _validatedOutputValue(value);
  if (copy is! Map<String, Object?>) throw PluginProtocolException(code);
  return copy;
}

Map<String, Object?> _validatedOutputEnvelope(Map<String, Object?> value) {
  return _validatedOutputValue(value)! as Map<String, Object?>;
}

Object? _validatedOutputValue(Object? value) {
  return const BoundedJsonCodec(
    maxBytes: PluginProtocolLimits.maxOutputBytes,
    hardMaxBytes: PluginProtocolLimits.maxOutputBytes,
  ).validateAndCopy(value);
}

void _expectFields(Map<String, Object?> map, Set<String> expected) {
  if (map.length != expected.length || !map.keys.every(expected.contains)) {
    throw const PluginProtocolException('envelope.fields.invalid');
  }
}

void _expectOutcomeFields(Map<String, Object?> map) {
  final hasResult = map.containsKey('result');
  final hasError = map.containsKey('error');
  if (map.length != 2 || hasResult == hasError) {
    throw const PluginProtocolException('envelope.outcome.invalid');
  }
}

void _version(Map<String, Object?> map) {
  if (map['version'] != PluginWireProtocolV1.wireVersion) {
    throw const PluginProtocolException('envelope.version.unsupported');
  }
}

int _integer(Map<String, Object?> map, String field) {
  final value = map[field];
  if (value is! int) throw const PluginProtocolException('envelope.field.type');
  return value;
}

String _string(Map<String, Object?> map, String field) {
  final value = map[field];
  if (value is! String) throw const PluginProtocolException('envelope.field.type');
  return value;
}

PluginError _error(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const PluginProtocolException('error.not_object');
  }
  _expectFields(value, const {'category', 'code'});
  final category = _decodeErrorCategory(_string(value, 'category'));
  final code = _string(value, 'code');
  validateIdentifier(code, 'error.code.invalid');
  return PluginError(category: category, code: code);
}

String _encodeErrorCategory(PluginErrorCategory category) {
  return switch (category) {
    PluginErrorCategory.pluginException => 'pluginException',
    PluginErrorCategory.protocolViolation => 'protocolViolation',
    PluginErrorCategory.hostDenied => 'hostDenied',
    PluginErrorCategory.timeout => 'timeout',
    PluginErrorCategory.executionLimit => 'executionLimit',
    PluginErrorCategory.cancelled => 'cancelled',
    PluginErrorCategory.engineFailure => 'engineFailure',
  };
}

PluginErrorCategory _decodeErrorCategory(String value) {
  return switch (value) {
    'pluginException' => PluginErrorCategory.pluginException,
    'protocolViolation' => PluginErrorCategory.protocolViolation,
    'hostDenied' => PluginErrorCategory.hostDenied,
    'timeout' => PluginErrorCategory.timeout,
    'executionLimit' => PluginErrorCategory.executionLimit,
    'cancelled' => PluginErrorCategory.cancelled,
    'engineFailure' => PluginErrorCategory.engineFailure,
    _ => throw const PluginProtocolException('error.category.invalid'),
  };
}
