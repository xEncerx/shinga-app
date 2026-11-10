import 'dart:typed_data';

import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/plugins/domain/plugin_manager.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Immutable editor text captured for an analysis/run/install/export operation.
final class PluginEditorSnapshot {
  /// Captures the current text and revision of a workspace.
  PluginEditorSnapshot(PluginWorkspace project)
    : projectId = project.id,
      revision = project.revision,
      manifestText = project.manifestText,
      sourceText = project.sourceText;

  /// Genuine host project identity.
  final String projectId;

  /// Exact captured editor revision.
  final int revision;

  /// Captured manifest text.
  final String manifestText;

  /// Captured author source text.
  final String sourceText;
}

/// Structured non-executing analysis tied to one exact captured revision.
final class PluginAnalysisReport {
  /// Captures immutable analysis for a specific snapshot.
  PluginAnalysisReport(
    this.snapshot,
    this.valid,
    List<PluginDiagnostic> diagnostics,
    List<PluginMethodDescriptor> methods,
  ) : diagnostics = List.unmodifiable(diagnostics),
      methods = List.unmodifiable(methods);

  /// Text revision to which all offsets refer.
  final PluginEditorSnapshot snapshot;

  /// Whether package, profile and source preflight succeeded.
  final bool valid;

  /// Safe diagnostics, including real source ranges where tooling provides them.
  final List<PluginDiagnostic> diagnostics;

  /// Compiled-profile-derived typed methods, empty for an invalid draft.
  final List<PluginMethodDescriptor> methods;
}

/// Typed methods available through an editor; no public string/JSON invocation.
enum PluginSourceMethod {
  /// No parameters; returns ordered home sections or unsupported.
  home,

  /// No parameters; returns typed declarations.
  searchSchema,

  /// Typed fixed inputs; editor pagination state is session-owned.
  search,

  /// One source-local title ID.
  title,

  /// One source-local title ID; returns URL or unsupported.
  initialReadUrl,
}

/// A method descriptor derived from the admitted compiled profile.
final class PluginMethodDescriptor {
  /// Describes a method exposed by the admitted profile.
  PluginMethodDescriptor(this.method, this.required, this.returnType, List<String> parameterTypes)
    : parameterTypes = List.unmodifiable(parameterTypes);

  /// Typed application method identity.
  final PluginSourceMethod method;

  /// Whether the profile requires an implementation.
  final bool required;

  /// Author-facing profile return type.
  final String returnType;

  /// Author-facing profile parameter types, never raw invocation routing.
  final List<String> parameterTypes;
}

/// A closed typed editor invocation request.
sealed class PluginRunRequest {
  /// Creates a typed request; continuations are not caller-controlled JSON.
  const PluginRunRequest();
}

/// Runs the optional home operation.
final class PluginRunHome extends PluginRunRequest {
  /// Requests one home snapshot.
  const PluginRunHome();
}

/// Runs the local schema operation.
final class PluginRunSearchSchema extends PluginRunRequest {
  /// Requests one schema snapshot.
  const PluginRunSearchSchema();
}

/// Runs a fixed typed local search flow.
final class PluginRunSearch extends PluginRunRequest {
  /// Captures typed inputs; [loadMore] continues only this editor's same flow.
  const PluginRunSearch(this.input, {this.loadMore = false});

  /// Immutable query and typed local selections.
  final CatalogSearchInput input;

  /// Whether to consume this session's preceding search continuation.
  final bool loadMore;
}

/// Runs source-only title details.
final class PluginRunTitle extends PluginRunRequest {
  /// Uses one source-local title identity.
  const PluginRunTitle(this.titleId);

  /// Source-local title identity.
  final String titleId;
}

/// Runs the optional initial reader URL operation.
final class PluginRunInitialReadUrl extends PluginRunRequest {
  /// Uses one source-local title identity.
  const PluginRunInitialReadUrl(this.titleId);

  /// Source-local title identity.
  final String titleId;
}

/// A typed editor result instead of an SDK DTO or free JSON dispatch payload.
sealed class PluginRunValue {
  /// Creates a typed method result.
  const PluginRunValue();
}

/// Home result retaining source-local order and layout.
final class PluginRunHomeValue extends PluginRunValue {
  /// Captures home metadata.
  const PluginRunHomeValue(this.home);

  /// Validated home value.
  final CatalogHome home;
}

/// Local form declaration result.
final class PluginRunSchemaValue extends PluginRunValue {
  /// Captures a typed schema.
  const PluginRunSchemaValue(this.schema);

  /// Validated declaration value.
  final CatalogSearchSchema schema;
}

/// Search page result without exposing continuation routing authority.
final class PluginRunSearchValue extends PluginRunValue {
  /// Captures items and whether this editor can request another page.
  PluginRunSearchValue(List<CatalogTitlePreview> items, {required this.hasMore})
    : items = List.unmodifiable(items);

  /// Ordered search items.
  final List<CatalogTitlePreview> items;

  /// Whether the editor retains a next continuation.
  final bool hasMore;
}

/// Source title details result.
final class PluginRunTitleValue extends PluginRunValue {
  /// Captures source-only details.
  const PluginRunTitleValue(this.title);

  /// Validated title metadata.
  final CatalogTitleDetails title;
}

/// Initial reader URL result.
final class PluginRunUrlValue extends PluginRunValue {
  /// Captures a validated remote URL.
  const PluginRunUrlValue(this.url);

  /// Initial reader URL.
  final Uri url;
}

/// A revision/run-correlated editor event.
sealed class PluginEditorEvent {
  /// Couples output to its exact captured text revision.
  const PluginEditorEvent(this.revision, this.runId);

  /// Exact source revision.
  final int revision;

  /// Host run identity, absent for explicit analysis events.
  final String? runId;
}

/// Explicit analysis completion, including stale reports without overwriting text.
final class PluginEditorAnalysis extends PluginEditorEvent {
  /// Carries the exact revision and diagnostics.
  PluginEditorAnalysis(this.report) : super(report.snapshot.revision, null);

  /// Captured analysis report.
  final PluginAnalysisReport report;
}

/// One run has captured its immutable input.
final class PluginEditorRunStarted extends PluginEditorEvent {
  /// Associates subsequent output with a stable snapshot.
  PluginEditorRunStarted(this.snapshot, String runId) : super(snapshot.revision, runId);

  /// Captured text unaffected by later edits.
  final PluginEditorSnapshot snapshot;
}

/// A live redacted context.logger entry from the isolated test installation.
final class PluginEditorLog extends PluginEditorEvent {
  /// Correlates diagnostics without exposing secret plaintext.
  const PluginEditorLog(super.revision, super.runId, this.entry);

  /// Host-redacted log entry.
  final PluginLogEntry entry;
}

/// One successful typed editor run.
final class PluginEditorRunSucceeded extends PluginEditorEvent {
  /// Carries one typed result and exact captured environment.
  const PluginEditorRunSucceeded(super.revision, super.runId, this.value, this.environment);

  /// Typed result.
  final PluginRunValue value;

  /// Actual post-admission settings/locale attribution.
  final SourceEnvironment environment;
}

/// One failed or unsupported editor run.
final class PluginEditorRunFailed extends PluginEditorEvent {
  /// Carries a stable failure without raw source exceptions.
  const PluginEditorRunFailed(super.revision, super.runId, this.reason);

  /// Exhaustive unsuccessful outcome retaining its typed source/preparation cause.
  final PluginEditorFailure reason;
}

/// One explicitly cancelled editor run.
final class PluginEditorRunCancelled extends PluginEditorEvent {
  /// Prevents cancelled output being mistaken for a successful result.
  const PluginEditorRunCancelled(super.revision, super.runId, [this.diagnostic]);

  /// Original trusted transport context, absent for local cancellation.
  final SourceDiagnostic? diagnostic;
}

/// One editor run that exceeded its execution deadline.
final class PluginEditorRunTimedOut extends PluginEditorEvent {
  /// Distinguishes timeout from cancellation and provider failure.
  const PluginEditorRunTimedOut(super.revision, super.runId, [this.diagnostic]);

  /// Original trusted execution deadline context.
  final SourceDiagnostic? diagnostic;
}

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

/// Opaque host-owned project identity and current editor text.
abstract interface class PluginWorkspace {
  /// Stable project identity.
  String get id;

  /// Current manifest draft.
  String get manifestText;

  /// Current source draft.
  String get sourceText;

  /// Current editor revision.
  int get revision;
}

/// Host-owned project creation, editing, installation and signed export.
abstract interface class PluginAuthoringApi {
  /// Creates a new workspace from supplied text.
  Future<PluginWorkspace> createProject({required String manifestText, required String sourceText});

  /// Reopens a host-owned project identity.
  Future<PluginWorkspace> openProject(String id);

  /// Acquires a bounded repository template, optionally cancelling the acquisition.
  Future<PluginWorkspace> createFromTemplate(
    Uri repository, {
    String ref = 'HEAD',
    PluginCancellationToken? cancellation,
  });

  /// Opens an isolated editor owned by its caller.
  PluginEditor openEditor(PluginWorkspace project);

  /// Captures an unsigned local installation decision for explicit confirmation.
  Future<PluginInstallDecision> prepareInstall(PluginWorkspace project);

  /// Signs and exports the current captured workspace.
  ///
  /// Host shutdown rejects new exports and drains an admitted export before
  /// releasing the borrowed signing authority.
  Future<Uint8List> exportZip(PluginWorkspace project);
}

/// Caller-owned isolated editor and test execution lifetime.
abstract interface class PluginEditor {
  /// Workspace owned by the authoring host.
  PluginWorkspace get project;

  /// Revision-correlated analysis, run and log events.
  Stream<PluginEditorEvent> get events;

  /// Latest analysis if it still matches the current revision.
  PluginAnalysisReport? get currentAnalysis;

  /// Detached current text snapshot.
  PluginEditorSnapshot get snapshot;

  /// Updates and durably saves draft text.
  Future<void> update({String? manifestText, String? sourceText});

  /// Analyzes the current snapshot.
  Future<PluginAnalysisReport> analyze();

  /// Explicitly grants a subset of requested test network hosts.
  void approveNetwork(List<NetworkHostPattern> hosts);

  /// Reads isolated masked test settings.
  Future<PluginSettingsView> readTestSettings();

  /// Applies a revision-checked partial test settings patch.
  Future<PluginSettingsView> patchTestSettings({
    required int expectedRevision,
    required List<PluginSettingChange> changes,
  });

  /// Reads isolated redacted test logs.
  PluginLogView readTestLogs();

  /// Runs a typed invocation on a captured revision.
  Future<void> run(PluginRunRequest request);

  /// Cancels and drains an active run.
  Future<void> cancel();

  /// Clears isolated settings, logs and continuation.
  Future<void> clearTestState();

  /// Cancels and drains work and releases isolated resources.
  Future<void> close();
}
