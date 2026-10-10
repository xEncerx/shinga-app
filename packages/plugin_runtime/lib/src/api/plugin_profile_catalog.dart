import 'dart:collection';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/api/plugin_api_adapter.dart';
import 'package:plugin_runtime/src/api/plugin_api_registry.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:plugin_runtime/src/execution/plugin_runtime_adapter.dart';
import 'package:plugin_runtime/src/execution/plugin_runtime_adapter_registry.dart';

/// Links exact compiled API and runtime implementations once per composition.
///
/// Catalog identity is execution provenance, not a persisted or public version.
/// No catalog, adapter, or resolved profile is sent to a worker isolate.
final class PluginProfileCatalog {
  /// Validates the compiled graph before inspecting any untrusted package.
  PluginProfileCatalog({required this.apiRegistry, required this.runtimeAdapters}) {
    final linked = Map<PluginRuntimeAdapter, Map<int, ResolvedPluginProfile>>.identity();
    for (final version in apiRegistry.supportedVersions) {
      final api = apiRegistry.adapterForVersion(version)!;
      for (final adapter in runtimeAdapters.registeredAdapters) {
        final adapterId = adapter.id;
        final identity = api.bridgeForRuntime(adapterId);
        if (identity == null) continue;
        final bridge = adapter.bridgeFor(identity);
        final bridgeIdentity = bridge?.identity;
        if (identity.pluginApiVersion != version ||
            identity.runtimeAdapterId != adapterId ||
            bridgeIdentity == null ||
            bridgeIdentity.pluginApiVersion != version ||
            bridgeIdentity.runtimeAdapterId != adapterId ||
            bridgeIdentity.runtimeProfileId != identity.runtimeProfileId) {
          throw ArgumentError('Incoherent compiled API/runtime profile.');
        }
        (linked[adapter] ??= {})[version] = ResolvedPluginProfile._(this, api, bridge!, identity);
      }
    }
    linked.updateAll((_, profiles) => Map.unmodifiable(profiles));
    _profiles = UnmodifiableMapView(linked);
  }

  /// Exact supported public APIs.
  final PluginApiRegistry apiRegistry;

  /// Entry-extension authority for this composition.
  final PluginRuntimeAdapterRegistry runtimeAdapters;

  late final Map<PluginRuntimeAdapter, Map<int, ResolvedPluginProfile>> _profiles;

  /// Selects the already linked profile for an inspected API and entry.
  ResolvedPluginProfile? resolve(int apiVersion, PluginEntryPath entry) {
    final adapter = runtimeAdapters.adapterForEntry(entry);
    return adapter == null ? null : _profiles[adapter]?[apiVersion];
  }

  /// Whether [profile] was resolved by this exact composition.
  bool owns(ResolvedPluginProfile profile) => identical(profile._catalog, this);
}

/// An opaque, immutable compiled selection with composition-local provenance.
///
/// Only its catalog can mint a selection; equal external IDs from another
/// composition do not authorize execution.
final class ResolvedPluginProfile {
  ResolvedPluginProfile._(
    this._catalog,
    this.apiAdapter,
    this.runtimeBridge,
    this.identity,
  ) : capabilities = Set.unmodifiable(apiAdapter.capabilities),
      hostOperations = Set.unmodifiable(apiAdapter.hostOperations),
      workerEntrypoint = runtimeBridge.workerEntrypoint;
  final PluginProfileCatalog _catalog;

  /// The already selected API implementation.
  final PluginApiAdapter apiAdapter;

  /// The already selected runtime implementation.
  final PluginRuntimeBridge runtimeBridge;

  /// The exact immutable identity established during composition.
  final PluginRuntimeBridgeIdentity identity;

  /// The owned capability eligibility established during composition.
  final Set<String> capabilities;

  /// The owned native authorization surface established during composition.
  final Set<PluginHostOperation> hostOperations;

  /// The compiled worker entrypoint selected during composition.
  final PluginWorkerEntrypoint workerEntrypoint;
}
