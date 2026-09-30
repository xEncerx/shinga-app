import 'package:plugin_runtime/src/execution/plugin_executable_artifact.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:plugin_runtime/src/execution/plugin_invocation.dart';

/// Supervisor-owned capabilities prepared after scheduler admission.
abstract interface class PluginHostCapabilities {
  /// Binds an inspected artifact to its host-owned installation and captures a snapshot.
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  );
}

/// One invocation's immutable worker snapshot and authorized host operations.
abstract interface class PluginHostSession {
  /// Sendable JSON settings and host-owned platform/locale at admission.
  Map<String, Object?> get snapshot;

  /// Executes one authorized storage command without trusting interpreted identity.
  Future<Object?> call(PluginStorageCommand command, PluginCancellationToken? cancellationToken);

  /// Accepts a bounded diagnostic entry; false counts as one dropped entry.
  bool log(String level, String message, Object? details, String invocationId, int callId);

  /// Records a rejected best-effort entry without allowing log spam to affect execution.
  void dropLogs(int count);

  /// Captures a safe host-generated failure code in the same plugin log ring.
  void capture(String code, String invocationId, [int? callId]);
}
