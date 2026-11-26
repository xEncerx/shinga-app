import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';

/// Reports a safe validation failure from an exact Plugin API profile.
final class PluginApiValidationException implements Exception {
  /// Creates a failure whose API-specific detail remains inside the profile.
  const PluginApiValidationException();
}

/// Identifies one exact runtime bridge selected by a Plugin API profile.
final class PluginRuntimeBridgeIdentity {
  /// Creates the coherent identity exposed by an exact API/runtime bridge.
  PluginRuntimeBridgeIdentity({
    required this.bridgeRevision,
    required this.runtimeAdapterId,
    required this.runtimeProfileId,
  }) {
    if (bridgeRevision <= 0) {
      throw ArgumentError.value(bridgeRevision, 'bridgeRevision', 'must be positive');
    }
    if (runtimeAdapterId.trim().isEmpty) {
      throw ArgumentError.value(runtimeAdapterId, 'runtimeAdapterId', 'must not be blank');
    }
    if (runtimeProfileId.trim().isEmpty) {
      throw ArgumentError.value(runtimeProfileId, 'runtimeProfileId', 'must not be blank');
    }
  }

  /// The internal compiled bridge revision, not the public environment version.
  final int bridgeRevision;

  /// The runtime adapter selected for this bridge.
  final String runtimeAdapterId;

  /// The exact compiled profile implemented by the runtime adapter.
  final String runtimeProfileId;
}

/// Describes the single public environment and its compiled runtime bridges.
abstract interface class PluginApiAdapter {
  /// Internal revision used to link a matching runtime bridge.
  int get bridgeRevision;

  /// The trusted SDK package URI author source must import.
  String get trustedSdkUri;

  /// The exact method names exposed by this Plugin API.
  List<String> get methodNames;

  /// Methods every provider must implement directly.
  Set<String> get requiredMethodNames;

  /// Methods a provider may inherit from the SDK base implementation.
  Set<String> get optionalMethodNames;

  /// The capability identifiers compiled into this prerelease profile.
  Set<String> get capabilities;

  /// The exact native host operations supported by this profile.
  Set<PluginHostOperation> get hostOperations;

  /// Selects the exact bridge for [runtimeAdapterId], or `null` when unsupported.
  PluginRuntimeBridgeIdentity? bridgeForRuntime(String runtimeAdapterId);

  /// Checks a method's native input type and returns the same validated value.
  Object? validateMethodParams(String method, Object? params);

  /// Checks a successful native result type and returns the same validated value.
  Object? validateMethodResult(String method, Object? result);
}
