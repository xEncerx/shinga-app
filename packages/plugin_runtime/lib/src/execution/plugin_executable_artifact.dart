import 'dart:typed_data';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/api/plugin_profile_catalog.dart';
import 'package:plugin_runtime/src/package/loading/manifest_load_result.dart';
import 'package:plugin_runtime/src/package/loading/plugin_manifest_loader.dart';
import 'package:plugin_runtime/src/package/package_diagnostic.dart';
import 'package:plugin_runtime/src/package/reader/reader.dart';

part '../package/inspection/plugin_package_inspection.dart';
part '../package/inspection/plugin_package_inspector.dart';

/// Immutable inspected plugin input bound to one coherent compiled profile.
final class PluginExecutableArtifact {
  PluginExecutableArtifact._({
    required this.pluginId,
    required this.pluginVersion,
    required this.environmentRequirement,
    required this.profile,
    required this.entryPath,
    required List<int> entryBytes,
  }) : _entryBytes = Uint8List.fromList(entryBytes);

  /// The manifest plugin identity bound to these exact bytes.
  final String pluginId;

  /// The manifest plugin version bound to these exact bytes.
  final String pluginVersion;

  /// The exact environment requirement from the inspected manifest.
  final PluginApiVersion environmentRequirement;

  /// The manifest entry path bound to this artifact.
  final String entryPath;

  /// The registered runtime adapter identity.
  String get adapterId => profile.identity.runtimeAdapterId;

  /// The exact compiled runtime profile identity.
  String get runtimeProfileId => profile.identity.runtimeProfileId;

  /// The opaque selection minted by the inspecting composition.
  final ResolvedPluginProfile profile;

  final Uint8List _entryBytes;

  /// Copies the immutable author entry for one isolate payload boundary.
  Uint8List copyEntryBytes() => Uint8List.fromList(_entryBytes);
}

/// The result of adapter-owned source preflight.
final class PluginArtifactBuildResult {
  /// Creates a failed source inspection.
  PluginArtifactBuildResult.failure(List<PackageDiagnostic> diagnostics)
    : diagnostics = List.unmodifiable(diagnostics),
      entryBytes = null;

  /// Creates a successful source inspection from trusted adapter-owned bytes.
  PluginArtifactBuildResult.success(
    List<int> this.entryBytes, {
    List<PackageDiagnostic> diagnostics = const [],
  }) : diagnostics = List.unmodifiable(diagnostics);

  /// Safe structural diagnostics in deterministic order.
  final List<PackageDiagnostic> diagnostics;

  /// Ephemeral validated reader bytes transferred to the inspector.
  final List<int>? entryBytes;

  /// Whether source preflight completed without errors.
  bool get isValid => entryBytes != null && !diagnostics.hasErrors;
}

PluginExecutableArtifact _mintPluginExecutableArtifact({
  required PluginManifest manifest,
  required ResolvedPluginProfile profile,
  required List<int> entryBytes,
}) {
  return PluginExecutableArtifact._(
    pluginId: manifest.id.value,
    pluginVersion: manifest.version.value,
    environmentRequirement: manifest.pluginApiVersion,
    profile: profile,
    entryPath: manifest.entry.value,
    entryBytes: entryBytes,
  );
}
