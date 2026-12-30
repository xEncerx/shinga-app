import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';
import 'package:shinga/features/settings/application/ad_blocker_control.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';
import 'package:shinga/features/settings/domain/repositories/app_settings_repository.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:talker/talker.dart';
import 'package:webview_guardian/webview_guardian.dart';

/// Dependencies of the application.
abstract interface class Dependencies {
  /// The state from the closest instance of this class.
  factory Dependencies.of(BuildContext context) => InheritedDependencies.of(context);

  /// Logger
  abstract final Talker logger;

  /// Durable installation, settings and redacted diagnostic API.
  abstract final PluginManagerApi pluginManager;

  /// Typed source operations and incremental sessions.
  abstract final SourceCatalogApi sourceCatalog;

  /// Local-first membership, metadata, personal state and immutable cover APIs.
  abstract final LibraryApplication library;

  /// Optional synchronization, including independent local review counts.
  abstract final SyncCubit sync;

  /// Durable global and logical-source search history.
  abstract final SearchHistoryRepository searchHistory;

  /// Host-owned authoring workspaces and isolated editor sessions.
  abstract final PluginAuthoringApi pluginAuthoring;

  /// Secure device signing identity and explicit key transfer.
  abstract final PluginSigningIdentity pluginSigningIdentity;

  /// App settings repository
  abstract final AppSettingsRepository appSettingsRepository;

  /// Applied network routing settings.
  abstract final NetworkSettings networkSettings;

  /// Built-in plugin headers shown as the baseline in the settings editor.
  abstract final Map<String, String> defaultPluginHeaders;

  /// Validates and normalizes host-wide plugin header entries.
  abstract final Map<String, String> Function(Iterable<MapEntry<String, String>>)
  validatePluginHeaders;

  /// AdBlocker service
  abstract final AdblockService adBlocker;

  /// Application-owned filter engine status and recovery actions.
  abstract final AdBlockerControl filters;

  /// WebView observer
  abstract final StreamWebViewObserver webViewObserver;

  /// App router
  abstract final AppRouter appRouter;

  /// Releases long-lived services and persistence resources.
  Future<void> dispose();
}

/// Mutable dependencies used during initialization. After initialization, dependencies are frozen and become immutable.
final class $MutableDependencies implements Dependencies {
  /// Creates a [$MutableDependencies] instance.
  $MutableDependencies() : context = {}, _disposer = _DependencyDisposer();

  /// Initialization context
  final Map<Object?, Object?> context;

  final _DependencyDisposer _disposer;

  /// Registers a resource cleanup callback in initialization order.
  void addDisposer(FutureOr<void> Function() dispose) => _disposer.add(dispose);

  @override
  late Talker logger;
  @override
  late PluginManagerApi pluginManager;
  @override
  late SourceCatalogApi sourceCatalog;
  @override
  late LibraryApplication library;
  @override
  late SyncCubit sync;
  @override
  late SearchHistoryRepository searchHistory;
  @override
  late PluginAuthoringApi pluginAuthoring;
  @override
  late PluginSigningIdentity pluginSigningIdentity;
  @override
  late AppSettingsRepository appSettingsRepository;
  @override
  late NetworkSettings networkSettings;
  @override
  Map<String, String> get defaultPluginHeaders => PluginNetworkService.defaultHeaders;
  @override
  late Map<String, String> Function(Iterable<MapEntry<String, String>>) validatePluginHeaders;
  @override
  late AdblockService adBlocker;
  @override
  late AdBlockerControl filters;
  @override
  late StreamWebViewObserver webViewObserver;
  @override
  late AppRouter appRouter;

  @override
  Future<void> dispose() => _disposer.dispose();

  /// Freezes the dependencies, making them immutable.
  Dependencies freeze() => _$ImmutableDependencies(
    logger: logger,
    pluginManager: pluginManager,
    sourceCatalog: sourceCatalog,
    library: library,
    sync: sync,
    searchHistory: searchHistory,
    pluginAuthoring: pluginAuthoring,
    pluginSigningIdentity: pluginSigningIdentity,
    appSettingsRepository: appSettingsRepository,
    networkSettings: networkSettings,
    validatePluginHeaders: validatePluginHeaders,
    adBlocker: adBlocker,
    filters: filters,
    webViewObserver: webViewObserver,
    appRouter: appRouter,
    disposer: _disposer,
  );
}

final class _$ImmutableDependencies implements Dependencies {
  const _$ImmutableDependencies({
    required this.logger,
    required this.pluginManager,
    required this.sourceCatalog,
    required this.library,
    required this.sync,
    required this.searchHistory,
    required this.pluginAuthoring,
    required this.pluginSigningIdentity,
    required this.appSettingsRepository,
    required this.networkSettings,
    required this.validatePluginHeaders,
    required this.adBlocker,
    required this.filters,
    required this.webViewObserver,
    required this.appRouter,
    required this._disposer,
  });

  final _DependencyDisposer _disposer;

  @override
  final Talker logger;
  @override
  final PluginManagerApi pluginManager;
  @override
  final SourceCatalogApi sourceCatalog;
  @override
  final LibraryApplication library;
  @override
  final SyncCubit sync;
  @override
  final SearchHistoryRepository searchHistory;
  @override
  final PluginAuthoringApi pluginAuthoring;
  @override
  final PluginSigningIdentity pluginSigningIdentity;
  @override
  final AppSettingsRepository appSettingsRepository;
  @override
  final NetworkSettings networkSettings;
  @override
  Map<String, String> get defaultPluginHeaders => PluginNetworkService.defaultHeaders;
  @override
  final Map<String, String> Function(Iterable<MapEntry<String, String>>) validatePluginHeaders;
  @override
  final AdblockService adBlocker;
  @override
  final AdBlockerControl filters;
  @override
  final StreamWebViewObserver webViewObserver;
  @override
  final AppRouter appRouter;

  @override
  Future<void> dispose() => _disposer.dispose();
}

final class _DependencyDisposer {
  final List<FutureOr<void> Function()> _callbacks = [];
  Future<void>? _disposal;

  void add(FutureOr<void> Function() callback) {
    if (_disposal != null) throw StateError('Dependencies have already been disposed.');
    _callbacks.add(callback);
  }

  Future<void> dispose() => _disposal ??= Future<void>.microtask(_dispose);

  Future<void> _dispose() async {
    Object? firstError;
    StackTrace? firstStackTrace;
    for (final callback in _callbacks.reversed) {
      try {
        await callback();
      } on Object catch (error, stackTrace) {
        if (firstError == null) {
          firstError = error;
          firstStackTrace = stackTrace;
        } else {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              context: ErrorDescription('while releasing another application dependency'),
            ),
          );
        }
      }
    }
    _callbacks.clear();

    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }
}
