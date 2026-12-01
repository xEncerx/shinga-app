part of 'network_settings_controller.dart';

/// Independent connectivity results and apply lifecycle.
final class NetworkSettingsState extends Equatable {
  /// Creates a snapshot without retaining proxy credentials.
  NetworkSettingsState({
    Map<NetworkProxyMode, NetworkCheckState> checks = const {},
    this.apply = const NetworkApply$Idle(),
  }) : checks = Map.unmodifiable(checks);

  /// Current checks keyed by routing mode.
  final Map<NetworkProxyMode, NetworkCheckState> checks;

  /// Validation and persistence lifecycle.
  final NetworkApplyState apply;

  @override
  List<Object?> get props => [checks, apply];
}

/// Mutually exclusive apply phases.
sealed class NetworkApplyState extends Equatable {
  const NetworkApplyState();

  @override
  List<Object?> get props => [];
}

/// No outstanding apply or validation feedback.
final class NetworkApply$Idle extends NetworkApplyState {
  /// Creates an idle phase.
  const NetworkApply$Idle();
}

/// The selected proxy URL is invalid.
final class NetworkApply$Invalid extends NetworkApplyState {
  /// Creates a validation rejection.
  const NetworkApply$Invalid();
}

/// Settings are being persisted.
final class NetworkApply$Pending extends NetworkApplyState {
  /// Creates a pending phase.
  const NetworkApply$Pending();
}

/// Persistence failed.
final class NetworkApply$Failure extends NetworkApplyState {
  /// Creates a failed phase.
  const NetworkApply$Failure();
}

/// A connectivity check's observable phase.
sealed class NetworkCheckState extends Equatable {
  const NetworkCheckState();
}

/// A check is running.
final class NetworkCheck$Pending extends NetworkCheckState {
  /// Creates a pending phase.
  const NetworkCheck$Pending();

  @override
  List<Object?> get props => [];
}

/// A completed check's connectivity result.
final class NetworkCheck$Result extends NetworkCheckState {
  /// Creates a result.
  const NetworkCheck$Result(this.connected);

  /// Whether the remote connectivity check succeeded.
  final bool connected;

  @override
  List<Object?> get props => [connected];
}
