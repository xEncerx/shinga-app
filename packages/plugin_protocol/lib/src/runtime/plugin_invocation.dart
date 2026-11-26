import 'package:plugin_protocol/src/runtime/bounded_native_graph.dart';
import 'package:plugin_protocol/src/runtime/internal/protocol_validation.dart';
import 'package:plugin_protocol/src/runtime/plugin_invocation_contracts.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

/// A bounded invocation sent only between same-binary isolates.
///
/// Callers must supply immutable model values validated for the selected method.
final class CapturedPluginInvocationRequest implements PluginInvocationRequest {
  /// Captures admission data before scheduling or asynchronous preparation.
  factory CapturedPluginInvocationRequest({
    required String invocationId,
    required String pluginId,
    required String pluginVersion,
    required String method,
    required Object? params,
    required NativeGraphModelVisitor visitModel,
  }) {
    validateIdentifier(invocationId, 'invocation.id.invalid');
    validateIdentifier(pluginId, 'invocation.plugin_id.invalid', maxBytes: 253);
    validateIdentifier(pluginVersion, 'invocation.plugin_version.invalid');
    validateIdentifier(method, 'invocation.method.invalid');
    if (!RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(method)) {
      throw const PluginProtocolException('invocation.method.invalid');
    }
    const BoundedNativeGraph(
      maxBytes: PluginProtocolLimits.maxInvocationInputBytes,
    ).measure(params, visitModel);
    return CapturedPluginInvocationRequest._(
      invocationId,
      pluginId,
      pluginVersion,
      method,
      params,
    );
  }

  const CapturedPluginInvocationRequest._(
    this.invocationId,
    this.pluginId,
    this.pluginVersion,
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
  final String method;
  @override
  final Object? params;
}
