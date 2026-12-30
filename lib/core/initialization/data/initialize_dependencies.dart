import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/core/storage/storage_exception.dart';
import 'package:shinga/core/storage/store_paths.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/data/library_image_files.dart';
import 'package:shinga/features/library/data/library_sources.dart';
import 'package:shinga/features/plugins/data/plugin_application.dart';
import 'package:shinga/features/search/data/search_history_repository_impl.dart';
import 'package:shinga/features/settings/data/ad_blocker_observer.dart';
import 'package:shinga/features/settings/data/ad_blocker_service.dart';
import 'package:shinga/features/settings/data/localization_service.dart';
import 'package:shinga/features/settings/data/network_settings_service.dart';
import 'package:shinga/features/settings/data/repositories/app_settings_repository_impl.dart';
import 'package:shinga/features/sync/application/sync_lan.dart';
import 'package:shinga/features/sync/application/sync_runtime.dart';
import 'package:shinga/features/sync/application/sync_session.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:system_proxy_reader/system_proxy_reader.dart';
import 'package:talker/talker.dart';
import 'package:webview_guardian/webview_guardian.dart';
import 'package:window_manager/window_manager.dart';

/// Initializes the application's dependencies.
Future<Dependencies> $initializeDependencies({
  void Function(int progress, String message)? onProgress,
}) async {
  final deps = $MutableDependencies();
  final steps = _initializationSteps;
  var currentStep = 0;

  try {
    for (final step in steps.entries) {
      currentStep++;
      final percent = (currentStep * 100 ~/ steps.length).clamp(0, 100);
      onProgress?.call(percent, step.key);
      await step.value(deps);
    }
    return deps.freeze();
  } on Object catch (error, stackTrace) {
    try {
      await deps.dispose();
    } on Object catch (cleanupError, cleanupStack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: cleanupError,
          stack: cleanupStack,
          context: ErrorDescription('while cleaning up failed initialization'),
        ),
      );
    }
    Error.throwWithStackTrace(error, stackTrace);
  }
}

final Map<String, FutureOr<void> Function($MutableDependencies deps)> _initializationSteps = {
  'Platform initialization': (_) async {
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      final window = WindowManager.instance.getCurrent();
      if (window == null) {
        throw StateError('The native application window is not available.');
      }
      window
        ..setSize(const Size(1230, 720).toNative(), false)
        ..isVisibleInTaskbar = true
        ..isAlwaysOnTop = kDebugMode;
    }
  },
  'Initialize logger': (deps) {
    deps.logger = Talker();
  },

  'Setup system proxy': (deps) async {
    final previousOverrides = HttpOverrides.current;
    final overrides = ProxyHttpOverrides(const SystemProxySettings());
    final settings = NetworkSettingsService(overrides);
    await settings.initialize();
    HttpOverrides.global = overrides;
    deps
      ..networkSettings = settings
      ..addDisposer(() async {
        await settings.dispose();
        if (identical(HttpOverrides.current, overrides)) HttpOverrides.global = previousOverrides;
      });
  },

  'Initialize storages': (deps) async {
    final paths = StorePaths.inspect(await getApplicationSupportDirectory());
    final database = AppDatabase.open(paths);
    deps.addDisposer(database.close);

    try {
      await database.customSelect('SELECT 1').getSingle();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        StorageInitializationException('Failed to initialize app database: $error'),
        stackTrace,
      );
    }

    deps
      ..appSettingsRepository = AppSettingsRepositoryImpl(database.appSettingsDao)
      ..searchHistory = SearchHistoryRepositoryImpl(database.searchHistoryDao);
    deps.context['paths'] = paths;
  },

  'Initialize localization': (deps) async {
    final localizationService = LocalizationService(deps.appSettingsRepository);
    deps.addDisposer(localizationService.dispose);
    await localizationService.initialize();
  },

  'Initialize plugins': (deps) async {
    final pluginHost = await PluginHostPersistence.open(
      currentLocale: () =>
          LocaleTag.tryParse(LocaleSettings.currentLocale.flutterLocale.toLanguageTag())!,
    );
    deps.addDisposer(pluginHost.dispose);
    final pluginNetwork = PluginNetworkService();
    deps
      ..validatePluginHeaders = PluginNetworkService.validateUserHeaders
      ..addDisposer(pluginNetwork.dispose);
    final initialSettings = await deps.appSettingsRepository.getSettings();
    initialSettings.fold(
      (failure) => throw failure,
      (settings) => pluginNetwork.replaceUserHeaders(settings.pluginHeaders?.entries),
    );
    final headerSubscription = deps.appSettingsRepository.watchSettings().listen(
      (settings) => pluginNetwork.replaceUserHeaders(settings.pluginHeaders?.entries),
      onError: (Object error, StackTrace stack) => FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError('Plugin header settings observation failed (${error.runtimeType})'),
          stack: stack,
          context: ErrorDescription('while observing plugin header settings'),
        ),
      ),
    );
    deps.addDisposer(headerSubscription.cancel);
    final signingIdentity = PluginSigningIdentity();
    deps.addDisposer(signingIdentity.dispose);
    final plugins = await PluginApplication.open(
      persistence: pluginHost,
      network: pluginNetwork,
      signingIdentity: signingIdentity,
      currentLocale: () =>
          LocaleTag.tryParse(LocaleSettings.currentLocale.flutterLocale.toLanguageTag())!,
      platform: Platform.operatingSystem,
      onRestoreFailure: (failure) => deps.logger.warning(
        '[Plugins] Rejected persisted installation '
        '${failure.reference.installationId}: ${failure.diagnosticCodes.join(', ')}',
      ),
    );
    deps
      ..addDisposer(plugins.dispose)
      ..pluginManager = plugins.manager
      ..sourceCatalog = plugins.catalog
      ..pluginAuthoring = plugins.authoring
      ..pluginSigningIdentity = signingIdentity;
  },

  'Initialize local library': (deps) async {
    final paths = deps.context.remove('paths')! as StorePaths;
    final library = await LibraryApplication.open(
      paths.library,
      CatalogLibrarySources(deps.pluginManager, deps.sourceCatalog),
      const LibraryImageFiles(),
    );
    deps
      ..library = library
      ..addDisposer(library.dispose);
    final session = SyncSession(paths.cloud, library.store);
    final sync = SyncCubit(SyncRuntime(session, SyncLan(session)));
    deps
      ..sync = sync
      ..addDisposer(sync.close);
  },

  'Initialize ad blocker': (deps) async {
    final observer = StreamWebViewObserver(delegates: [AdBlockerObserver(deps.logger)]);
    deps.addDisposer(observer.dispose);
    final adBlockerService = AdBlockerService(
      settingsRepository: deps.appSettingsRepository,
      observer: observer,
    );
    deps.addDisposer(adBlockerService.dispose);
    final adBlocker = await adBlockerService.initialize();
    deps
      ..webViewObserver = observer
      ..filters = adBlockerService
      ..adBlocker = adBlocker;
  },

  'Initialize router': (deps) {
    final router = AppRouter();
    deps
      ..appRouter = router
      ..addDisposer(router.dispose);
  },
};
