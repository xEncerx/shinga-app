import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/runtime/bounded_json_codec.dart';
import 'package:plugin_protocol/src/runtime/plugin_error.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

/// A version-neutral request to invoke one plugin method.
abstract interface class PluginInvocationRequest {
  /// The caller-generated correlation identifier.
  String get invocationId;

  /// The inspected plugin identity.
  String get pluginId;

  /// The inspected plugin release version.
  String get pluginVersion;

  /// The exact Plugin API selected for this invocation.
  int get pluginApiVersion;

  /// The plugin method to execute.
  String get method;

  /// The bounded JSON-compatible input value.
  Object? get params;
}

/// An owned, bounded terminal outcome for same-binary invocation transport.
///
/// Constructors enforce the success/error invariant before isolate delivery;
/// adapters cannot supply a mutable or unsendable alternative implementation.
/// Successful payloads have 10000 nodes and container depth 31 (root depth zero),
/// without an envelope node reserve; their byte ceiling remains 262121.
@immutable
final class PluginInvocationResponse {
  /// Captures a successful JSON result, including a successful `null` result.
  PluginInvocationResponse.success(Object? value)
    : result = const BoundedJsonCodec(
        maxBytes: PluginProtocolLimits.maxInvocationOutputBytes,
        hardMaxBytes: PluginProtocolLimits.maxOutputBytes,
        maxContainerDepth: PluginProtocolLimits.maxInvocationPayloadDepth,
      ).validateAndCopy(value),
      error = null;

  /// Creates a failure retaining only the validated safe error.
  const PluginInvocationResponse.failure(PluginError this.error) : result = null;

  /// The owned result when [isSuccess] is true.
  final Object? result;

  /// The safe error when [isSuccess] is false.
  final PluginError? error;

  /// Whether this response is successful, including a successful `null` result.
  bool get isSuccess => error == null;
}
