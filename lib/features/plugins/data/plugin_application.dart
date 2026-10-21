import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:shinga/features/plugins/data/source_error_mapper.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart' as sdk;
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart' as wire;

part 'package:shinga/features/plugins/data/plugin_authoring.dart';
part 'package:shinga/features/plugins/data/plugin_errors.dart';
part 'package:shinga/features/plugins/data/plugin_manager.dart';
part 'package:shinga/features/plugins/data/source_catalog.dart';
part 'package:shinga/features/plugins/data/source_profile_adapter.dart';

/// Owns one profile graph, scheduler and lifecycle for application plugin APIs.
final class PluginApplication {
  PluginApplication._(
    this._persistence,
    this._host,
    this.signingIdentity,
    this._locale,
    this._platform,
  ) {
    final profiles = PluginProfileCatalog(
      apiRegistry: PluginApiRegistry(adapters: const [D4rtPluginApiV1Profile()]),
      runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
    );
    _inspector = PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      catalog: profiles,
    );
    _executor = PluginRuntimeExecutor(
      catalog: profiles,
      scheduler: PluginInvocationScheduler(),
      currentLocale: _locale,
      hostCapabilities: _host,
    );
    manager = PluginManager._(this);
    catalog = SourceCatalog._(this);
    authoring = PluginAuthoring._(this);
  }

  /// Rehydrates metadata and exact artifacts without calling provider methods.
  ///
  /// Persistence and network remain owned by the outer DI lifecycle; dispose
  /// this composition before closing either host service.
  static Future<PluginApplication> open({
    required PluginHostPersistence persistence,
    required PluginNetworkService network,
    required PluginSigningIdentity signingIdentity,
    required LocaleTag Function() currentLocale,
    required String platform,
  }) async {
    final host = PluginHostComposition(
      bindings: persistence.bindings,
      prepareStorage: persistence.prepareBinding,
      network: network,
    );
    final app = PluginApplication._(persistence, host, signingIdentity, currentLocale, platform);
    try {
      await persistence.registry.open();
      await app.manager._restore();
      return app;
    } on Object {
      await app.dispose();
      rethrow;
    }
  }

  final PluginHostPersistence _persistence;
  final PluginHostComposition _host;
  final LocaleTag Function() _locale;
  final String _platform;
  late final PluginPackageInspector _inspector;
  late final PluginRuntimeExecutor _executor;
  var _serial = 0;
  bool _closed = false;

  /// Durable installation/settings/log boundary.
  late final PluginManager manager;

  /// Typed source operations and incremental sessions.
  late final SourceCatalog catalog;

  /// Host-owned projects and snapshot-based editor execution.
  late final PluginAuthoring authoring;

  /// Independent secure device Ed25519 identity.
  final PluginSigningIdentity signingIdentity;

  String _invocationId() => 'app-${++_serial}';

  /// Drains editor/catalog/lifecycle work before host services can be closed.
  Future<void> dispose() => _disposal ??= _dispose();
  Future<void>? _disposal;
  Future<void> _dispose() async {
    _closed = true;
    await Future.wait([
      authoring._dispose(),
      catalog._dispose(),
      manager._dispose(),
    ]);
  }
}

final class _ExecutionOwner {
  _ExecutionOwner(this.app, this.artifact);
  final PluginApplication app;
  final PluginExecutableArtifact artifact;
  final Map<PluginCancellationController, Future<void>> _active = {};
  bool _stopped = false;

  Future<PluginInvocationResponse> invoke(
    String method,
    Object? params, {
    PluginCancellationToken? cancellation,
    PluginError? Function(PluginHostSnapshot)? validateEnvironment,
  }) async {
    if (_stopped || app._closed) return _failure('source.unavailable');
    final controller = PluginCancellationController();
    final finished = Completer<void>();
    _active[controller] = finished.future;
    final registration = cancellation?.register(controller.cancel);
    try {
      final result = await app._executor.invoke(
        artifact: artifact,
        invocationId: app._invocationId(),
        method: method,
        params: params,
        limits: PluginInvocationLimits(),
        cancellationToken: controller.token,
        validateEnvironment: validateEnvironment,
        awaitSettlement: true,
      );
      return controller.token.isCancelled
          ? PluginInvocationResponse.failure(
              PluginError(category: PluginErrorCategory.cancelled, code: 'invocation.cancelled'),
            )
          : result;
    } finally {
      registration?.unregister();
      unawaited(_active.remove(controller));
      finished.complete();
    }
  }

  Future<void> stop() async {
    _stopped = true;
    final work = _active.entries.toList();
    for (final entry in work) {
      entry.key.cancel();
    }
    await Future.wait(work.map((entry) => entry.value));
  }
}

PluginInvocationResponse _failure(String code) => PluginInvocationResponse.failure(
  PluginError(category: PluginErrorCategory.hostDenied, code: code),
);
