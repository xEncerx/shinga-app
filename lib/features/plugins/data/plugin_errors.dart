part of 'package:shinga/features/plugins/data/plugin_application.dart';

/// The inspected input whose author must correct structural diagnostics.
enum PluginPreparationSubject {
  /// An imported installation package.
  package,

  /// A host-owned authoring project.
  project,
}

/// Exhaustive safe preparation rejections without raw source or archive content.
sealed class PluginPreparationException implements Exception {
  /// Owns immutable structural diagnostics shared by all preparation consumers.
  PluginPreparationException([List<PluginDiagnostic> diagnostics = const []])
    : diagnostics = List.unmodifiable(diagnostics);

  /// Bounded manifest/package/source diagnostics, never arbitrary exceptions.
  final List<PluginDiagnostic> diagnostics;
}

/// A manifest must be corrected before its input can be inspected.
final class PluginManifestRejected extends PluginPreparationException {
  /// Retains the input owner and immutable structural diagnostics.
  PluginManifestRejected(this.subject, List<PluginDiagnostic> diagnostics) : super(diagnostics);

  /// Input requiring manifest correction.
  final PluginPreparationSubject subject;
}

/// Profile inspection rejected the package or project.
final class PluginContentRejected extends PluginPreparationException {
  /// Retains the input owner and immutable inspection diagnostics.
  PluginContentRejected(this.subject, List<PluginDiagnostic> diagnostics) : super(diagnostics);

  /// Input requiring source/package correction.
  final PluginPreparationSubject subject;
}

/// An imported package lacks a valid authenticated signature.
final class PluginSignatureRejected extends PluginPreparationException {
  /// Requires a correctly signed package without changing trust policy.
  PluginSignatureRejected();
}

/// A persisted installation snapshot has inconsistent authority metadata.
final class PluginInstallationSnapshotInvalid extends PluginPreparationException {
  /// Rejects rehydration without resetting private installation data.
  PluginInstallationSnapshotInvalid();
}

/// Authoring input exceeds existing bounded text or source limits.
final class PluginProjectTooLarge extends PluginPreparationException {
  /// Does not retain the oversized source or manifest.
  PluginProjectTooLarge();
}

/// A requested template snapshot could not be acquired successfully.
final class PluginTemplateUnavailable extends PluginPreparationException {
  /// Preserves safe HTTP status context without retaining a response body.
  PluginTemplateUnavailable(this.statusCode);

  /// Unsuccessful template snapshot response status.
  final int statusCode;
}

/// A template archive does not have the required safe repository wrapper.
final class PluginTemplateWrapperInvalid extends PluginPreparationException {
  /// Does not retain arbitrary archive paths or contents.
  PluginTemplateWrapperInvalid();
}

/// Authoring acquisition was cancelled before publication.
final class PluginPreparationCancelled extends PluginPreparationException {
  /// Keeps explicit cancellation distinct from invalid input.
  PluginPreparationCancelled();
}

/// An editor continuation no longer matches its captured input or revision.
final class PluginEditorSearchStale extends PluginPreparationException {
  /// Requires a new editor search flow instead of reusing the continuation.
  PluginEditorSearchStale();
}

/// Exhaustive unsuccessful editor outcomes with their structured application cause.
sealed class PluginEditorFailure {
  /// Creates a redacted failed-run reason.
  const PluginEditorFailure();

  /// Classifies one correlated terminal event without diagnostic-string heuristics.
  PluginEditorEvent terminal(int revision, String runId, {bool cancelled = false}) {
    if (cancelled) return PluginEditorRunCancelled(revision, runId);
    return switch (this) {
      PluginEditorSourceFailure(:final cause) => switch (cause) {
        SourceCancelled(:final diagnostic) => PluginEditorRunCancelled(revision, runId, diagnostic),
        SourceTimedOut(:final diagnostic) => PluginEditorRunTimedOut(revision, runId, diagnostic),
        _ => PluginEditorRunFailed(revision, runId, this),
      },
      PluginEditorPreparationFailure() ||
      PluginEditorUnsupported() ||
      PluginEditorUnexpectedFailure() => PluginEditorRunFailed(revision, runId, this),
    };
  }
}

/// A source operation failed within an editor run.
final class PluginEditorSourceFailure extends PluginEditorFailure {
  /// Retains typed transport/application recovery and diagnostic context.
  const PluginEditorSourceFailure(this.cause);

  /// Exhaustive source failure, not a raw provider exception.
  final SourceFailureReason cause;
}

/// Editor preparation rejected the captured project or continuation.
final class PluginEditorPreparationFailure extends PluginEditorFailure {
  /// Retains immutable structural diagnostics and the specific preparation cause.
  const PluginEditorPreparationFailure(this.cause);

  /// Typed preparation rejection for the captured revision.
  final PluginPreparationException cause;
}

/// The requested optional provider operation is not implemented.
final class PluginEditorUnsupported extends PluginEditorFailure {
  /// Keeps unsupported distinct from a provider failure or empty success.
  const PluginEditorUnsupported();
}

/// An unexpected editor orchestration failure has no safe exposed exception.
final class PluginEditorUnexpectedFailure extends PluginEditorFailure {
  /// Never retains source text, secrets, raw exception text or stacks.
  const PluginEditorUnexpectedFailure();
}
