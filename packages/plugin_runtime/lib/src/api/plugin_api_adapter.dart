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
    required this.pluginApiVersion,
    required this.runtimeAdapterId,
    required this.runtimeProfileId,
  }) {
    if (pluginApiVersion <= 0) {
      throw ArgumentError.value(pluginApiVersion, 'pluginApiVersion', 'must be positive');
    }
    if (runtimeAdapterId.trim().isEmpty) {
      throw ArgumentError.value(runtimeAdapterId, 'runtimeAdapterId', 'must not be blank');
    }
    if (runtimeProfileId.trim().isEmpty) {
      throw ArgumentError.value(runtimeProfileId, 'runtimeProfileId', 'must not be blank');
    }
  }

  /// The exact Plugin API version implemented by this bridge.
  final int pluginApiVersion;

  /// The runtime adapter selected for this bridge.
  final String runtimeAdapterId;

  /// The exact compiled profile implemented by the runtime adapter.
  final String runtimeProfileId;
}

/// Selects one exact public Plugin API and its internal transport.
abstract interface class PluginApiAdapter {
  /// The exact positive Plugin API version implemented by this adapter.
  int get pluginApiVersion;

  /// The exact internal wire protocol selected for this Plugin API.
  int get wireProtocolVersion;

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

  /// Validates method parameters and returns canonical boundary JSON.
  Object? validateMethodParams(String method, Object? params);

  /// Validates a successful method result and returns canonical boundary JSON.
  Object? validateMethodResult(String method, Object? result);
}
