import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/runtime/plugin_error.dart';

/// A version-neutral request to invoke one plugin method.
abstract interface class PluginInvocationRequest {
  /// The caller-generated correlation identifier.
  String get invocationId;

  /// The inspected plugin identity.
  String get pluginId;

  /// The inspected plugin release version.
  String get pluginVersion;

  /// The plugin method to execute.
  String get method;

  /// The immutable native input value.
  Object? get params;
}

/// A terminal outcome for same-binary invocation transport.
///
/// A successful value must be an immutable native graph. The worker checks its
/// aggregate budget and method type before sending the envelope.
@immutable
final class PluginInvocationResponse {
  /// Creates a successful outcome, including a successful `null` result.
  const PluginInvocationResponse.success(Object? value) : result = value, error = null;

  /// Creates a failure retaining only the validated safe error.
  const PluginInvocationResponse.failure(PluginError this.error) : result = null;

  /// The owned result when [isSuccess] is true.
  final Object? result;

  /// The safe error when [isSuccess] is false.
  final PluginError? error;

  /// Whether this response is successful, including a successful `null` result.
  bool get isSuccess => error == null;
}
