part of 'plugin_headers_controller.dart';

/// Mutually exclusive header validation and save phases.
sealed class PluginHeadersState extends Equatable {
  const PluginHeadersState();

  @override
  List<Object?> get props => [];
}

/// No operation or outstanding feedback.
final class PluginHeaders$Idle extends PluginHeadersState {
  /// Creates an idle phase.
  const PluginHeaders$Idle();
}

/// Header validation rejected the draft.
final class PluginHeaders$Invalid extends PluginHeadersState {
  /// Creates a validation rejection.
  const PluginHeaders$Invalid();
}

/// The atomic settings write is in progress.
final class PluginHeaders$Pending extends PluginHeadersState {
  /// Creates a pending phase.
  const PluginHeaders$Pending();
}

/// The write or an unexpected validation failure was reported.
final class PluginHeaders$Failure extends PluginHeadersState {
  /// Creates a failure phase.
  const PluginHeaders$Failure();
}
