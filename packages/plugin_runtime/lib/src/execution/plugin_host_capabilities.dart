import 'package:plugin_runtime/src/execution/plugin_executable_artifact.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:plugin_runtime/src/execution/plugin_host_snapshot.dart';
import 'package:plugin_runtime/src/execution/plugin_invocation.dart';

/// Supervisor-owned capabilities prepared after scheduler admission.
abstract interface class PluginHostCapabilities {
  /// Binds an inspected artifact to its installation after scheduler admission.
  ///
  /// Identity and environment are fixed when preparation starts, even when
  /// settings capture waits for host work. Later rebinding cannot change them.
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  );
}

/// One invocation's immutable worker snapshot and authorized host operations.
///
/// The snapshot survives rebinding and host disposal. Host operations remain
/// subject to their collaborator lifetimes; a snapshot is not reopening authority.
abstract interface class PluginHostSession {
  /// Owned settings and host environment, unaffected by later host changes.
  PluginHostSnapshot get snapshot;

  /// Executes one authorized storage command without trusting interpreted identity.
  ///
  /// Logical invocation termination cancels the token and detaches reply delivery
  /// without awaiting this future. Queued/precommit work must honor cancellation;
  /// an already-started commit must finish. Late success or failure is not sent
  /// to the terminated worker and does not add invocation diagnostics.
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  );

  /// Executes HTTP separately from storage and retains physical transport ownership.
  ///
  /// Termination detaches reply delivery, but this future must settle before its
  /// transport resources are released. A cancelled request must not close siblings.
  Future<PluginHttpOutcome> http(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  );

  /// Accepts a bounded diagnostic entry; false counts as one dropped entry.
  bool log(PluginHostLog entry, String invocationId, int callId);

  /// Records a rejected best-effort entry without allowing log spam to affect execution.
  void dropLogs(int count);

  /// Captures a safe host-generated failure code in the same plugin log ring.
  void capture(String code, String invocationId, [int? callId]);
}
