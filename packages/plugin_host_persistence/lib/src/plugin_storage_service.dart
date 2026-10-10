import 'package:plugin_host_persistence/src/plugin_host_work_cancelled.dart';
import 'package:plugin_host_persistence/src/plugin_installation_store.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Executes storage without retaining settings, device-key, or facade authority.
final class PluginStorageService {
  /// Shares only the installation database lifetime owner.
  PluginStorageService(this._store);

  final PluginInstallationStore _store;
  var _stopped = false;

  /// Stops new session admission while previously admitted work drains.
  void stop() => _stopped = true;

  /// Rejects input before installation admission and awaits started commits.
  ///
  /// Commands own their validated values before any installation wait. Domain
  /// rejections do not open the database. Cancellation may skip queued work but
  /// cannot detach a transaction from its physical commit completion.
  Future<PluginStorageOutcome> execute(
    String id,
    PluginStorageCommand command,
    PluginCancellationToken? cancellation,
  ) async {
    if (_stopped) throw StateError('Plugin host storage is disposed');
    switch (command) {
      case PluginStorageRejected():
        return PluginStorageFailure(command.error);
      case PluginStorageRead():
        return await _withinInstallation(
          id,
          (handle) => handle.storage.read(command),
          cancellation,
        );
      case PluginStorageWrite():
        return await _withinInstallation(
          id,
          (handle) => handle.storage.write(command, cancellation),
          cancellation,
        );
    }
  }

  Future<PluginStorageOutcome> _withinInstallation(
    String id,
    Future<PluginStorageOutcome> Function(PluginInstallationHandle) action,
    PluginCancellationToken? cancellation,
  ) async {
    try {
      return await _store.execute(id, action, cancellationToken: cancellation);
    } on PluginHostWorkCancelled {
      return const PluginStorageFailure(PluginStorageFailureCode.capabilityDenied);
    }
  }
}
