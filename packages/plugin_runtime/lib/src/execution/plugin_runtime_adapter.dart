import 'dart:async';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/api/plugin_api_adapter.dart';
import 'package:plugin_runtime/src/execution/plugin_executable_artifact.dart';
import 'package:plugin_runtime/src/execution/plugin_worker.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_reader.dart';

/// Language adapter registered with the shared plugin runtime.
abstract interface class PluginRuntimeAdapter {
  /// Stable compiled identity used when the catalog links a profile.
  String get id;

  /// Exact case-sensitive entry extensions handled by this adapter.
  Set<String> get entryExtensions;

  /// Resolves one exact API-specific bridge implementation.
  PluginRuntimeBridge? bridgeFor(PluginRuntimeBridgeIdentity identity);
}

/// One exact API-specific implementation within a language runtime adapter.
abstract interface class PluginRuntimeBridge {
  /// The coherent identity implemented by this bridge.
  PluginRuntimeBridgeIdentity get identity;

  /// Performs profile-specific source preflight without executing plugin code.
  Future<PluginArtifactBuildResult> inspect(
    PluginPackageReader package,
    PluginManifest manifest,
    PluginApiAdapter apiAdapter,
  );

  /// Derives the sendable worker payload from an execution-authorized artifact.
  Object? createWorkerPayload(PluginExecutableArtifact artifact);

  /// Runs bridge-specific behavior inside a runtime-created worker.
  PluginWorkerEntrypoint get workerEntrypoint;
}

/// Adapter behavior invoked inside the runtime-owned worker isolate.
typedef PluginWorkerEntrypoint =
    FutureOr<PluginInvocationResponse> Function(
      PluginWorkerContext context,
      Object? adapterPayload,
    );
