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

/// Local correction needed without exposing the rejected header.
enum HeaderProblem {
  /// Invalid syntax or host-reserved name.
  name,

  /// Repeated normalized name.
  duplicate,

  /// Unsupported characters in the value.
  value,

  /// Individually valid fields exceed the aggregate host limit.
  budget,
}

/// Header validation rejected the draft.
final class PluginHeaders$Invalid extends PluginHeadersState {
  /// Creates a validation rejection.
  const PluginHeaders$Invalid(this.index, this.problem);

  /// Position in the submitted draft, invalidated on any edit.
  final int index;

  /// Correction to show beside the affected field.
  final HeaderProblem problem;

  @override
  List<Object?> get props => [index, problem];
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
