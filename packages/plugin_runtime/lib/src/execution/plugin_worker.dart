import 'package:plugin_protocol/plugin_protocol.dart';

/// Language-independent services available inside one plugin worker.
final class PluginWorkerContext {
  /// Creates the context supplied to a registered adapter entrypoint.
  const PluginWorkerContext({
    required this.request,
    required this.deadlineEpochMicroseconds,
  });

  /// The bounded invocation request decoded by the shared worker runtime.
  final PluginInvocationRequest request;

  /// The higher-resolution absolute deadline available to adapter controls.
  final int deadlineEpochMicroseconds;
}
