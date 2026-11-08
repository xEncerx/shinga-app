part of 'plugin_application.dart';

/// The inspected input whose author must correct structural diagnostics.
enum PluginPreparationSubject {
  /// An imported installation package.
  package,

  /// A host-owned authoring project.
  project,
}

/// Exhaustive safe preparation rejections without raw source or archive content.
sealed class PluginPreparationFailure extends AppFailure {
  /// Owns immutable structural diagnostics shared by all preparation consumers.
  PluginPreparationFailure({required super.code, List<PluginDiagnostic> diagnostics = const []})
    : diagnostics = List.unmodifiable(diagnostics);

  /// Bounded manifest/package/source diagnostics, never arbitrary exceptions.
  final List<PluginDiagnostic> diagnostics;
}

/// A manifest must be corrected before its input can be inspected.
final class PluginManifestRejected extends PluginPreparationFailure {
  /// Retains the input owner and immutable structural diagnostics.
  PluginManifestRejected(this.subject, List<PluginDiagnostic> diagnostics)
    : super(code: 'PluginManifestRejected', diagnostics: diagnostics);

  /// Input requiring manifest correction.
  final PluginPreparationSubject subject;
}

/// Profile inspection rejected the package or project.
final class PluginContentRejected extends PluginPreparationFailure {
  /// Retains the input owner and immutable inspection diagnostics.
  PluginContentRejected(this.subject, List<PluginDiagnostic> diagnostics)
    : super(code: 'PluginContentRejected', diagnostics: diagnostics);

  /// Input requiring source/package correction.
  final PluginPreparationSubject subject;
}

/// An imported package lacks a valid authenticated signature.
final class PluginSignatureRejected extends PluginPreparationFailure {
  /// Requires a correctly signed package without changing trust policy.
  PluginSignatureRejected() : super(code: 'PluginSignatureRejected');
}

/// A persisted installation snapshot has inconsistent authority metadata.
final class PluginInstallationSnapshotInvalid extends PluginPreparationFailure {
  /// Rejects rehydration without resetting private installation data.
  PluginInstallationSnapshotInvalid() : super(code: 'PluginInstallationSnapshotInvalid');
}

/// Authoring input exceeds existing bounded text or source limits.
final class PluginProjectTooLarge extends PluginPreparationFailure {
  /// Does not retain the oversized source or manifest.
  PluginProjectTooLarge() : super(code: 'PluginProjectTooLarge');
}

/// A requested template snapshot could not be acquired successfully.
final class PluginTemplateUnavailable extends PluginPreparationFailure {
  /// Preserves safe HTTP status context without retaining a response body.
  PluginTemplateUnavailable(this.statusCode) : super(code: 'PluginTemplateUnavailable');

  /// Unsuccessful template snapshot response status.
  final int statusCode;
}

/// A template archive does not have the required safe repository wrapper.
final class PluginTemplateWrapperInvalid extends PluginPreparationFailure {
  /// Does not retain arbitrary archive paths or contents.
  PluginTemplateWrapperInvalid() : super(code: 'PluginTemplateWrapperInvalid');
}

/// Authoring acquisition was cancelled before publication.
final class PluginPreparationCancelled extends PluginPreparationFailure {
  /// Keeps explicit cancellation distinct from invalid input.
  PluginPreparationCancelled() : super(code: 'PluginPreparationCancelled');
}

/// An editor continuation no longer matches its captured input or revision.
final class PluginEditorSearchStale extends PluginPreparationFailure {
  /// Requires a new editor search flow instead of reusing the continuation.
  PluginEditorSearchStale() : super(code: 'PluginEditorSearchStale');
}

/// Exhaustive unsuccessful editor outcomes with their structured application cause.
sealed class PluginEditorFailure extends AppFailure {
  /// Creates a redacted failed-run reason.
  const PluginEditorFailure({required super.code});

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
  const PluginEditorSourceFailure(this.cause) : super(code: 'PluginEditorSourceFailure');

  /// Exhaustive source failure, not a raw provider exception.
  final SourceFailureReason cause;

  @override
  String get code => cause.code;
}

/// Editor preparation rejected the captured project or continuation.
final class PluginEditorPreparationFailure extends PluginEditorFailure {
  /// Retains immutable structural diagnostics and the specific preparation cause.
  const PluginEditorPreparationFailure(this.cause) : super(code: 'PluginEditorPreparationFailure');

  /// Typed preparation rejection for the captured revision.
  final PluginPreparationFailure cause;

  @override
  String get code => cause.code;
}

/// The requested optional provider operation is not implemented.
final class PluginEditorUnsupported extends PluginEditorFailure {
  /// Keeps unsupported distinct from a provider failure or empty success.
  const PluginEditorUnsupported() : super(code: 'PluginEditorUnsupported');
}

/// An unexpected editor orchestration failure has no safe exposed exception.
final class PluginEditorUnexpectedFailure extends PluginEditorFailure {
  /// Never retains source text, secrets, raw exception text or stacks.
  const PluginEditorUnexpectedFailure() : super(code: 'PluginEditorUnexpectedFailure');
}

/// A ZIP was rejected without retaining archive contents or passwords.
sealed class PluginArchiveFailure extends AppFailure {
  /// Preserves password retry and bounded archive recovery.
  const PluginArchiveFailure(this.failure, {required super.code});

  /// Safe package recovery category.
  final PluginZipFailure failure;
}

/// An encrypted archive requires an explicit password.
final class PluginArchivePasswordRequired extends PluginArchiveFailure {
  /// Leaves acquisition available for password submission.
  const PluginArchivePasswordRequired()
    : super(PluginZipFailure.passwordRequired, code: 'PluginArchivePasswordRequired');
}

/// Archive authentication or encrypted decoding failed.
final class PluginArchiveDecryptionFailed extends PluginArchiveFailure {
  /// Leaves acquisition available for a corrected password.
  const PluginArchiveDecryptionFailed()
    : super(PluginZipFailure.decryptionFailed, code: 'PluginArchiveDecryptionFailed');
}

/// Archive framing or integrity is invalid.
final class PluginArchiveCorrupt extends PluginArchiveFailure {
  /// Requires a new valid archive.
  const PluginArchiveCorrupt() : super(PluginZipFailure.corrupt, code: 'PluginArchiveCorrupt');
}

/// Archive compression or encryption is unsupported.
final class PluginArchiveUnsupported extends PluginArchiveFailure {
  /// Requires an archive in a supported format.
  const PluginArchiveUnsupported()
    : super(PluginZipFailure.unsupported, code: 'PluginArchiveUnsupported');
}

/// Archive paths or entry kinds violate package safety.
final class PluginArchiveUnsafe extends PluginArchiveFailure {
  /// Rejects unsafe input without exposing archive paths.
  const PluginArchiveUnsafe() : super(PluginZipFailure.unsafe, code: 'PluginArchiveUnsafe');
}

/// Archive input or expansion exceeds resource limits.
final class PluginArchiveTooLarge extends PluginArchiveFailure {
  /// Rejects oversized input before publication.
  const PluginArchiveTooLarge() : super(PluginZipFailure.tooLarge, code: 'PluginArchiveTooLarge');
}

/// Reading selected package content failed.
final class PluginPackageReadRejected extends AppFailure {
  /// Retains bounded package context without a raw storage cause.
  const PluginPackageReadRejected(this.failure, this.relativePath, this.maxBytes)
    : super(code: 'PluginPackageReadRejected');

  /// Typed package read recovery.
  final PluginPackageReadFailure failure;

  /// Package-local location for diagnostics only.
  final String relativePath;

  /// Applied byte budget, when present.
  final int? maxBytes;
}

/// A template request failed before a valid snapshot was available.
final class PluginTemplateDownloadFailed extends AppFailure {
  /// Does not retain network diagnostics or repository content.
  const PluginTemplateDownloadFailed() : super(code: 'PluginTemplateDownloadFailed');
}

/// Another settings writer committed first.
final class PluginSettingsRevisionConflict extends AppFailure {
  /// Requires reloading before another settings publication.
  const PluginSettingsRevisionConflict() : super(code: 'PluginSettingsRevisionConflict');
}

/// Typed settings or required values were rejected.
final class PluginSettingsRejected extends AppFailure {
  /// Requires correcting settings without publishing a partial patch.
  const PluginSettingsRejected() : super(code: 'PluginSettingsRejected');
}

/// Device-key authority is unavailable.
final class PluginSecretKeyUnavailable extends AppFailure {
  /// Preserves fail-closed secret recovery.
  const PluginSecretKeyUnavailable() : super(code: 'PluginSecretKeyUnavailable');
}

/// Plugin persistence could not complete an operation.
final class PluginPersistenceUnavailable extends AppFailure {
  /// Never retains paths, secret values or raw persistence errors.
  const PluginPersistenceUnavailable() : super(code: 'PluginPersistenceUnavailable');
}

/// An installation decision no longer matches current authority.
final class PluginInstallDecisionStale extends AppFailure {
  /// Requires preparing a new installation candidate.
  const PluginInstallDecisionStale() : super(code: 'PluginInstallDecisionStale');
}

/// Required installation warnings or replacement were not confirmed.
final class PluginInstallConfirmationRequired extends AppFailure {
  /// Requires explicit confirmation without changing trust policy.
  const PluginInstallConfirmationRequired() : super(code: 'PluginInstallConfirmationRequired');
}

/// Approved network authority exceeds the requested manifest.
final class PluginPermissionRejected extends AppFailure {
  /// Keeps requested authority as the upper bound.
  const PluginPermissionRejected() : super(code: 'PluginPermissionRejected');
}

/// An unexpected application operation has no safe exposed diagnostic.
final class PluginOperationFailed extends AppFailure {
  /// Never retains arbitrary exception text.
  const PluginOperationFailed() : super(code: 'PluginOperationFailed');
}

AppFailure? _expectedPluginFailure(Object error) => switch (error) {
  AppFailure() => error,
  PluginZipException(:final failure) => switch (failure) {
    PluginZipFailure.passwordRequired => const PluginArchivePasswordRequired(),
    PluginZipFailure.decryptionFailed => const PluginArchiveDecryptionFailed(),
    PluginZipFailure.corrupt => const PluginArchiveCorrupt(),
    PluginZipFailure.unsupported => const PluginArchiveUnsupported(),
    PluginZipFailure.unsafe => const PluginArchiveUnsafe(),
    PluginZipFailure.tooLarge => const PluginArchiveTooLarge(),
  },
  PluginPackageReadException(:final failure, :final relativePath, :final maxBytes) =>
    PluginPackageReadRejected(failure, relativePath, maxBytes),
  PluginSettingsConflict() => const PluginSettingsRevisionConflict(),
  PluginSettingsInvalid() => const PluginSettingsRejected(),
  PluginKeyUnavailable() => const PluginSecretKeyUnavailable(),
  FileSystemException() => const PluginPersistenceUnavailable(),
  _ => null,
};

Future<T> _pluginBoundary<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on Object catch (error, stack) {
    final failure = _expectedPluginFailure(error);
    if (failure == null || identical(failure, error)) rethrow;
    Error.throwWithStackTrace(failure, stack);
  }
}
