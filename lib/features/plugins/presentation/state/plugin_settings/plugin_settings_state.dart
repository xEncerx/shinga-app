part of 'plugin_settings_controller.dart';

/// Printable form state contains masked views only, never secret drafts.
@freezed
abstract class PluginSettingsState with _$PluginSettingsState {
  /// Represents current host view and action status.
  const factory PluginSettingsState({
    /// Current immutable definitions, ordinary values and secret presence.
    PluginSettingsView? view,

    /// Mutually exclusive operation lifecycle.
    @Default(PluginSettings$Idle()) PluginSettingsOperation operation,
  }) = _PluginSettingsState;

  const PluginSettingsState._();

  /// Whether competing form and lifecycle actions are blocked.
  bool get isLoading => operation is PluginSettings$Pending;

  /// The latest settings read or save failure.
  AppFailure? get failure => switch (operation) {
    PluginSettings$Failure(:final failure) => failure,
    _ => null,
  };

  /// Whether the latest operation successfully saved settings.
  bool get saved => operation is PluginSettings$Saved;
}

/// Mutually exclusive settings and lifecycle outcomes.
sealed class PluginSettingsOperation extends Equatable {
  const PluginSettingsOperation();

  @override
  List<Object?> get props => [];
}

/// No action is pending.
final class PluginSettings$Idle extends PluginSettingsOperation {
  /// Creates an idle phase.
  const PluginSettings$Idle();
}

/// An action is in flight.
final class PluginSettings$Pending extends PluginSettingsOperation {
  /// Creates a pending phase.
  const PluginSettings$Pending({this.saving = false});

  /// Only a patch owns the save button's progress indicator.
  final bool saving;

  @override
  List<Object?> get props => [saving];
}

/// Settings were saved.
final class PluginSettings$Saved extends PluginSettingsOperation {
  /// Creates a saved outcome.
  const PluginSettings$Saved();
}

/// The installation was removed.
final class PluginSettings$Uninstalled extends PluginSettingsOperation {
  /// Creates an uninstall outcome.
  const PluginSettings$Uninstalled();
}

/// A settings read or write failed.
final class PluginSettings$Failure extends PluginSettingsOperation {
  /// Retains the safe failure category.
  const PluginSettings$Failure(this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [failure];
}

/// A lifecycle action failed.
final class PluginSettings$LifecycleFailure extends PluginSettingsOperation {
  /// Retains the safe failure category.
  const PluginSettings$LifecycleFailure(this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [failure];
}
