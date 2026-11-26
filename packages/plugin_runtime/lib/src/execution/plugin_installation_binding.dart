import 'dart:async';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/execution/plugin_executable_artifact.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:plugin_runtime/src/execution/plugin_invocation.dart';

final _installationIdSyntax = RegExp(r'^[a-f0-9]{32}$');

/// Recognizes the opaque host-generated identity shared by installation services.
bool isPluginInstallationId(String value) => _installationIdSyntax.hasMatch(value);

/// Live HTTP authority supplied by the host, not by an interpreted identity.
abstract interface class PluginHttpSession {
  /// Identity owned by this live authority, matching its coherent binding.
  String get installationId;

  /// Executes an owned request under the captured installation's live authority.
  Future<PluginHttpOutcome> execute(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  );

  /// Invalidates admission and aborts public handles without awaiting native TLS.
  Future<void> stop();
}

/// A single immutable installation identity shared by storage and network.
final class PluginInstallationBinding {
  PluginInstallationBinding._(this.id, this.manifest, this.platform, this.artifact, this.http);

  /// Host-generated identity, never merely the plugin ID.
  final String id;

  /// Trusted manifest inspected by the host.
  final PluginManifest manifest;

  /// Supported host platform captured with this installation.
  final String platform;

  /// Exact inspected artifact authorized by this binding.
  final PluginExecutableArtifact artifact;

  /// Explicit host-owned live HTTP authority; absence denies HTTP.
  final PluginHttpSession? http;
}

/// One binding map shared by host composition, settings capture and storage.
final class PluginInstallationBindings {
  /// Creates an empty map without inferring approval from manifests.
  PluginInstallationBindings();
  final Map<String, PluginInstallationBinding> _bindings = {};
  bool _closed = false;
  Future<void>? _disposal;

  /// Replaces a trusted binding and synchronously stops old HTTP admission.
  void bind(
    PluginExecutableArtifact artifact,
    PluginManifest manifest,
    String installationId, {
    required String platform,
    PluginHttpSession? http,
  }) {
    if (_closed ||
        !isPluginInstallationId(installationId) ||
        (http != null && http.installationId != installationId) ||
        _bindings.values.any(
          (binding) =>
              binding.id == installationId && binding.artifact.pluginId != artifact.pluginId,
        ) ||
        artifact.pluginId != manifest.id.value ||
        artifact.pluginVersion != manifest.version.value ||
        artifact.environmentRequirement != manifest.pluginApiVersion ||
        !const {'windows', 'android'}.contains(platform)) {
      throw ArgumentError('Invalid host-owned installation binding');
    }
    final old = _bindings[artifact.pluginId];
    if (old?.http != null && !identical(old!.http, http)) {
      // stop claims admission synchronously; its owner retains physical work.
      unawaited(old.http!.stop());
    }
    _bindings[artifact.pluginId] = PluginInstallationBinding._(
      installationId,
      manifest,
      platform,
      artifact,
      http,
    );
  }

  /// Captures the exact binding before any asynchronous preparation can rebind it.
  PluginInstallationBinding? lookup(PluginExecutableArtifact artifact) {
    final binding = _bindings[artifact.pluginId];
    return !_closed && binding != null && identical(binding.artifact, artifact) ? binding : null;
  }

  /// Invalidates the binding before stopping outstanding HTTP work.
  Future<void> unbind(String pluginId) async {
    final binding = _bindings.remove(pluginId);
    await binding?.http?.stop();
  }

  /// Closes admission without taking ownership of deferred native TLS settlement.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    if (_closed) return;
    _closed = true;
    final bindings = _bindings.values.toList();
    _bindings.clear();
    await Future.wait(
      bindings.map((binding) async {
        await binding.http?.stop();
      }),
    );
  }
}
