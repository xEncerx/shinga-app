part of 'plugin_library_controller.dart';

/// Immutable plugin list and independent import action status.
@freezed
abstract class PluginLibraryState with _$PluginLibraryState {
  /// Captures the installed descriptors and action status.
  const factory PluginLibraryState({
    /// Current installation snapshot.
    required List<InstalledPlugin> plugins,

    /// Current import interaction.
    @Default(PluginImport$Idle()) PluginImportState interaction,
  }) = _PluginLibraryState;

  const PluginLibraryState._();

  /// Whether an import interaction is active.
  bool get importing => interaction is! PluginImport$Idle;
}

/// Mutually exclusive stages of one package import.
sealed class PluginImportState extends Equatable {
  const PluginImportState();
  @override
  List<Object?> get props => [];
}

/// No import is active.
final class PluginImport$Idle extends PluginImportState {
  /// Creates an idle stage.
  const PluginImport$Idle();
}

/// A package is being acquired.
final class PluginImport$Acquiring extends PluginImportState {
  /// Creates an acquisition stage.
  const PluginImport$Acquiring();
}

/// The package needs a password.
final class PluginImport$Password extends PluginImportState {
  /// Creates a password prompt stage.
  const PluginImport$Password();
}

/// Package inspection is in flight.
final class PluginImport$Preparing extends PluginImportState {
  /// Indicates whether inspection is running inside the password prompt.
  const PluginImport$Preparing(this.passwordPrompt);

  /// Whether the password dialog must remain visible.
  final bool passwordPrompt;

  @override
  List<Object?> get props => [passwordPrompt];
}

/// Password preparation failed and can be retried in the same dialog.
final class PluginImport$PasswordFailure extends PluginImportState {
  /// Carries a safe failure category.
  const PluginImport$PasswordFailure(this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [failure];
}

/// A candidate is ready for explicit confirmation.
final class PluginImport$Candidate extends PluginImportState {
  /// Carries the exact inspected candidate.
  const PluginImport$Candidate(this.candidate);

  /// Opaque installation authority.
  final PluginInstallDecision candidate;

  @override
  List<Object?> get props => [candidate];
}

/// A confirmed candidate is installing.
final class PluginImport$Installing extends PluginImportState {
  /// Creates an installation stage.
  const PluginImport$Installing();
}

/// The candidate was installed.
final class PluginImport$Installed extends PluginImportState {
  /// Carries the installed descriptor.
  const PluginImport$Installed(this.plugin);

  /// Installed concrete plugin.
  final InstalledPlugin plugin;

  @override
  List<Object?> get props => [plugin];
}

/// Acquisition, preparation, or installation failed.
final class PluginImport$Failure extends PluginImportState {
  /// Carries a safe failure category.
  const PluginImport$Failure(this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [failure];
}
