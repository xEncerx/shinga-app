import 'dart:typed_data';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/api/plugin_api_adapter.dart';
import 'package:plugin_runtime/src/api/plugin_api_registry.dart';
import 'package:plugin_runtime/src/execution/plugin_runtime_adapter_registry.dart';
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
    required _PluginCompiledProfileIdentity compiledProfile,
    required this.entryPath,
    required List<int> entryBytes,
  }) : _compiledProfile = compiledProfile,
       _entryBytes = Uint8List.fromList(entryBytes);

  /// The manifest plugin identity bound to these exact bytes.
  final String pluginId;

  /// The manifest plugin version bound to these exact bytes.
  final String pluginVersion;

  /// The exact Plugin API version bound to this artifact.
  int get pluginApiVersion => _compiledProfile.pluginApiVersion;

  /// The exact internal transport selected by the Plugin API adapter.
  int get wireProtocolVersion => _compiledProfile.wireProtocolVersion;

  /// The manifest entry path bound to this artifact.
  final String entryPath;

  /// The registered runtime adapter identity.
  String get adapterId => _compiledProfile.runtimeAdapterId;

  /// The exact compiled runtime profile identity.
  String get runtimeProfileId => _compiledProfile.runtimeProfileId;

  final _PluginCompiledProfileIdentity _compiledProfile;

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
  required PluginApiAdapter apiAdapter,
  required PluginRuntimeBridgeIdentity runtimeBridge,
  required List<int> entryBytes,
}) {
  return PluginExecutableArtifact._(
    pluginId: manifest.id.value,
    pluginVersion: manifest.version.value,
    compiledProfile: _PluginCompiledProfileIdentity(
      pluginApiVersion: manifest.pluginApiVersion.value,
      wireProtocolVersion: apiAdapter.wireProtocolVersion,
      runtimeAdapterId: runtimeBridge.runtimeAdapterId,
      runtimeProfileId: runtimeBridge.runtimeProfileId,
    ),
    entryPath: manifest.entry.value,
    entryBytes: entryBytes,
  );
}

final class _PluginCompiledProfileIdentity {
  const _PluginCompiledProfileIdentity({
    required this.pluginApiVersion,
    required this.wireProtocolVersion,
    required this.runtimeAdapterId,
    required this.runtimeProfileId,
  });

  final int pluginApiVersion;
  final int wireProtocolVersion;
  final String runtimeAdapterId;
  final String runtimeProfileId;
}
