import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Current readiness, without executing providers to discover configuration.
enum PluginReadiness {
  /// Enabled with all required settings available.
  ready,

  /// Explicitly disabled by the application user.
  disabled,

  /// Required declared settings or secrets have not been configured.
  configurationRequired,

  /// Persisted content no longer passes the current compiled profile.
  incompatible,
}

/// Acquisition provenance; a local flag in a manifest never establishes this.
enum PluginOrigin {
  /// Cryptographically authenticated imported package.
  imported,

  /// A genuine host-owned authoring project.
  localProject,
}

/// An immutable current installation descriptor safe for application consumers.
final class InstalledPlugin {
  /// Captures an immutable descriptor of an admitted installation.
  InstalledPlugin({
    required this.reference,
    required this.manifest,
    required this.digest,
    required this.origin,
    required this.signer,
    required this.signerKey,
    required this.enabled,
    required this.readiness,
    required List<NetworkHostPattern> grantedHosts,
  }) : grantedHosts = List.unmodifiable(grantedHosts);

  /// Concrete installation identity, not merely the manifest plugin ID.
  final SourceReference reference;

  /// Immutable inspected manifest.
  final PluginManifest manifest;

  /// Exact selected content identity.
  final String digest;

  /// Current acquisition provenance.
  final PluginOrigin origin;

  /// Authenticated trust classification or genuine local unsigned status.
  final PluginSignerStatus signer;

  /// Authenticated public key, absent for unsigned authoring projects.
  final String? signerKey;

  /// Explicit enablement preference, separate from configuration readiness.
  final bool enabled;

  /// Current non-executing readiness.
  final PluginReadiness readiness;

  /// Host-approved network authority.
  final List<NetworkHostPattern> grantedHosts;
}

/// One persisted installation rejected by normal manifest validation at startup.
final class PluginRestoreFailure {
  /// Captures its existing identity and safe structural diagnostic codes.
  PluginRestoreFailure(this.reference, List<String> diagnosticCodes)
    : diagnosticCodes = List.unmodifiable(diagnosticCodes);

  /// Identity of the unchanged persisted record.
  final SourceReference reference;

  /// Stable manifest diagnostics without untrusted source or secret values.
  final List<String> diagnosticCodes;
}

/// Observable comparison with the installation captured during preparation.
enum PluginInstallKind {
  /// No existing installation.
  fresh,

  /// Same authority and identical exact bytes; installation remains untouched.
  duplicate,

  /// Higher SemVer precedence under the same authority.
  update,

  /// Lower precedence; arbitrary stored data compatibility cannot be proven.
  downgrade,

  /// Changed exact content with equal SemVer precedence.
  samePrecedence,

  /// Changed signer or local project provenance requires empty replacement.
  cleanReplacement,
}

/// Warnings that must be explicitly acknowledged by the caller's confirmation.
enum PluginInstallWarning {
  /// Signature is valid but its key is not app-listed.
  unknownSigner,

  /// Lower version cannot prove compatibility with existing arbitrary storage.
  downgradeDataCompatibility,

  /// Same-precedence content will replace the active artifact.
  samePrecedenceReplacement,

  /// A new authority requires a new installation and empty state.
  differentAuthority,

  /// Requested destinations exceed the previously approved authority.
  expandedNetworkPermission,
}

/// Acquisition state retained while a password prompt can be retried/cancelled.
enum PluginPackageOpenState {
  /// No encrypted entries require a password.
  ready,

  /// Exact bytes are retained pending an explicit password submission.
  passwordRequired,

  /// Exact selected files have produced an immutable confirmation candidate.
  candidateReady,

  /// Explicit cancellation erased acquisition authority.
  closed,
}

/// A non-mutating acquisition whose owner must close it after confirmation.
abstract interface class PluginPackageAcquisition {
  /// Current acquisition state.
  PluginPackageOpenState get state;

  /// Inspects retained exact bytes; encrypted archives can be retried.
  Future<PluginInstallDecision> prepare({String? password});

  /// Erases acquisition and any unconsumed candidate authority.
  void close();
}

/// Opaque confirmation authority bound to the inspected bytes and prior state.
abstract interface class PluginInstallDecision {
  /// Inspected manifest.
  PluginManifest get manifest;

  /// Installation comparison.
  PluginInstallKind get kind;

  /// Warnings requiring explicit acknowledgement.
  List<PluginInstallWarning> get warnings;

  /// Newly requested network authority.
  List<NetworkHostPattern> get expandedHosts;

  /// Authenticated signer classification.
  PluginSignerStatus get signer;

  /// Authenticated key when present.
  String? get signerKey;

  /// Captured previous installation, if any.
  InstalledPlugin? get previous;

  /// Irrevocably discards this candidate.
  void discard();
}

/// Plugin installation, lifecycle, settings and redacted diagnostics capability.
abstract interface class PluginManagerApi {
  /// Current immutable installation descriptors.
  List<InstalledPlugin> get installed;

  /// Startup manifest rejections; their persisted records remain unchanged.
  List<PluginRestoreFailure> get restoreFailures;

  /// Emits the current snapshot and subsequent changes.
  Stream<List<InstalledPlugin>> watchInstalled();

  /// Captures exact ZIP bytes without installing them.
  PluginPackageAcquisition openZip(List<int> bytes);

  /// Installs only a current, explicitly confirmed host-issued decision.
  Future<InstalledPlugin> install(
    PluginInstallDecision candidate, {
    required List<NetworkHostPattern> grantedHosts,
    required Set<PluginInstallWarning> acknowledgedWarnings,
    bool cleanReplacement = false,
  });

  /// Changes enablement after draining active work.
  Future<void> setEnabled(SourceReference reference, {required bool enabled});

  /// Removes an installation and its owned data.
  Future<void> uninstall(SourceReference reference);

  /// Reads masked settings.
  Future<PluginSettingsView> readSettings(SourceReference reference);

  /// Acknowledges displayed settings reconciliation feedback.
  Future<void> acknowledgeSettingsMigration(SourceReference reference, int revision);

  /// Applies a revision-checked partial settings patch.
  Future<PluginSettingsView> patchSettings(
    SourceReference reference, {
    required int expectedRevision,
    required List<PluginSettingChange> changes,
  });

  /// Reads redacted installation diagnostics.
  PluginLogView readLogs(SourceReference reference, {String? level});

  /// Observes redacted installation diagnostics.
  Stream<PluginLogEntry> watchLogs(SourceReference reference);

  /// Clears installation diagnostics.
  void clearLogs(SourceReference reference);
}
