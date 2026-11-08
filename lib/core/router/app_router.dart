import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:shinga/core/core.dart';
import 'package:shinga/features/features.dart';

part 'app_router.gr.dart';

/// The main application router using AutoRoute for navigation.
@AutoRouterConfig()
class AppRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      page: AppShellRoute.page,
      path: '/',
      children: [
        AutoRoute(page: HomeRoute.page, path: '', initial: true),
        AutoRoute(page: LibraryBrowserRoute.page, path: 'library'),
        AutoRoute(page: PluginLibraryRoute.page, path: 'plugins'),
        AutoRoute(
          page: SettingsRoute.page,
          path: 'settings',
          children: [
            AutoRoute(page: SettingsMainRoute.page, initial: true),
            AutoRoute(page: SettingsAppearanceRoute.page),
            AutoRoute(page: SettingsReadingRoute.page),
            AutoRoute(page: SettingsCacheRoute.page),
            AutoRoute(page: SettingsAboutRoute.page),
            AutoRoute(page: SettingsAdBlockerRoute.page),
          ],
        ),
      ],
    ),
    AutoRoute(page: SourceHomeRoute.page, path: '/source'),
    AutoRoute(page: PluginInfoRoute.page, path: '/plugin-info'),
    AutoRoute(page: SearchRoute.page, path: '/search'),
    AutoRoute(page: LoggerRoute.page, path: '/logger'),
    AutoRoute(page: TitleDetailRoute.page, path: '/title'),
    AutoRoute(page: WebviewReaderRoute.page, path: '/reader'),
    AutoRoute(page: SettingsAdBlockerRoute.page, path: '/adblocker-settings'),
  ];
}
