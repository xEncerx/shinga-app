import 'dart:async';

import 'package:plugin_host_network/src/plugin_network_service.dart';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Storage preparation for an already captured coherent installation identity.
typedef PluginStoragePreparation =
    Future<PluginHostSession?> Function(
      PluginInstallationBinding binding,
      PluginCancellationToken? cancellationToken,
    );

/// Composes host capabilities without making persistence a transport owner.
final class PluginHostComposition implements PluginHostCapabilities {
  /// Uses the same binding map as persistence; there is no second artifact map.
  const PluginHostComposition({
    required this.bindings,
    required this.prepareStorage,
    required this.network,
  });

  /// Shared installation authority.
  final PluginInstallationBindings bindings;

  /// Storage/settings preparation, invoked with the captured binding.
  final PluginStoragePreparation prepareStorage;

  /// Independent transport owner; it never reads settings/secrets/backend clients.
  final PluginNetworkService network;

  /// Binds one identity with explicit host approval; omitted approvals deny HTTP.
  void bind(
    PluginExecutableArtifact artifact,
    PluginManifest manifest,
    String installationId, {
    required String platform,
    Iterable<NetworkHostPattern> grantedHosts = const [],
  }) {
    final http = network.bindInstallation(
      installationId,
      requestedHosts: manifest.permissions.network?.hosts ?? const [],
      grantedHosts: grantedHosts,
    );
    try {
      bindings.bind(artifact, manifest, installationId, platform: platform, http: http);
    } on Object {
      unawaited(http.stop());
      rethrow;
    }
  }

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) async {
    final binding = bindings.lookup(artifact);
    if (binding == null) return null;
    final storage = await prepareStorage(binding, cancellationToken);
    return storage == null ? null : _CompositeSession(storage, binding.http);
  }
}

final class _CompositeSession implements PluginHostSession {
  const _CompositeSession(this.storage, this.network);

  final PluginHostSession storage;
  final PluginHttpSession? network;

  @override
  PluginHostSnapshot get snapshot => storage.snapshot;

  @override
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) => storage.call(command, cancellationToken);

  @override
  Future<PluginHttpOutcome> http(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) async {
    final session = network;
    return session == null
        ? const PluginHttpFailure(PluginHttpErrorCode.denied)
        : await session.execute(command, cancellationToken);
  }

  @override
  bool log(PluginHostLog entry, String invocationId, int callId) =>
      storage.log(entry, invocationId, callId);

  @override
  void dropLogs(int count) => storage.dropLogs(count);

  @override
  void capture(String code, String invocationId, [int? callId]) =>
      storage.capture(code, invocationId, callId);
}
