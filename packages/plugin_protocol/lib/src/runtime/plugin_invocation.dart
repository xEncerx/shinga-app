import 'package:plugin_protocol/src/runtime/bounded_json_codec.dart';
import 'package:plugin_protocol/src/runtime/internal/protocol_validation.dart';
import 'package:plugin_protocol/src/runtime/plugin_invocation_contracts.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

/// An immutable, bounded invocation sent only between same-binary isolates.
///
/// The payload has 10000 nodes and container depth 31 (root depth zero), with
/// no virtual envelope node reserve; the input byte ceiling remains 260876.
final class CapturedPluginInvocationRequest implements PluginInvocationRequest {
  /// Captures admission data before scheduling or asynchronous preparation.
  factory CapturedPluginInvocationRequest({
    required String invocationId,
    required String pluginId,
    required String pluginVersion,
    required int pluginApiVersion,
    required String method,
    required Object? params,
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
    final captured = const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInvocationInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
      maxContainerDepth: PluginProtocolLimits.maxInvocationPayloadDepth,
    ).capture(params);
    return CapturedPluginInvocationRequest._(
      invocationId,
      pluginId,
      pluginVersion,
      pluginApiVersion,
      method,
      captured.value,
    );
  }

  const CapturedPluginInvocationRequest._(
    this.invocationId,
    this.pluginId,
    this.pluginVersion,
    this.pluginApiVersion,
    this.method,
    this.params,
  );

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
