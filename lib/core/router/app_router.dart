import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart' show Key;
import 'package:shinga/core/core.dart';
import 'package:shinga/features/home/home.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/reader/reader.dart';
import 'package:shinga/features/search/search.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/features/sync/presentation/view/devices_page.dart';
import 'package:shinga/features/sync/presentation/view/issues_page.dart';
import 'package:shinga/features/sync/presentation/view/pairing_page.dart';
import 'package:shinga/features/sync/presentation/view/sync_page.dart';
import 'package:shinga/features/title_detail/title_detail.dart';
import 'package:shinga/features/titles/titles.dart';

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
            AutoRoute(page: SettingsPluginsRoute.page),
            AutoRoute(page: SettingsBaseHeadersRoute.page),
            AutoRoute(page: SyncRoute.page),
            AutoRoute(page: SyncDevicesRoute.page),
            AutoRoute(page: SyncInviteRoute.page),
            AutoRoute(page: SyncJoinRoute.page),
            AutoRoute(page: SyncIssuesRoute.page),
            AutoRoute(page: SettingsNetworkRoute.page),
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
    AutoRoute(page: PluginLogsRoute.page, path: '/plugin-logs'),
    AutoRoute(page: SearchRoute.page, path: '/search'),
    AutoRoute(page: LoggerRoute.page, path: '/logger'),
    AutoRoute(page: TitleDetailRoute.page, path: '/title'),
    AutoRoute(
      page: SourceTransferRoute.page,
      path: '/source-transfer',
      children: [
        AutoRoute(page: TransferSearchRoute.page, initial: true),
        AutoRoute(page: TransferCandidateRoute.page),
      ],
    ),
    AutoRoute(page: ConflictReviewRoute.page, path: '/library/conflicts'),
    AutoRoute(page: MetadataEditorRoute.page, path: '/library/:id/edit'),
    AutoRoute(page: WebviewReaderRoute.page, path: '/reader'),
    AutoRoute(page: SettingsAdBlockerRoute.page, path: '/adblocker-settings'),
  ];
}
