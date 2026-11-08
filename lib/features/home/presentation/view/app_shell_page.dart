import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/features.dart';
import 'package:ui_kit/ui_kit.dart';

/// The shell page for the home feature.
///
/// Selects between [HomeWideLayout] and [HomeNarrowLayout] based on the
/// current breakpoint and renders the active tab via [AutoTabsRouter].
@RoutePage()
class AppShellPage extends StatelessWidget {
  /// Creates a [AppShellPage] widget.
  const AppShellPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AutoTabsRouter(
      routes: const [
        HomeRoute(),
        LibraryBrowserRoute(),
        PluginLibraryRoute(),
        SettingsRoute(),
      ],
      builder: (context, child) {
        final tabsRouter = AutoTabsRouter.of(context);

        if (context.isTabletOrLarger) {
          return HomeWideLayout(tabsRouter: tabsRouter, child: child);
        } else {
          return HomeNarrowLayout(tabsRouter: tabsRouter, child: child);
        }
      },
    );
  }
}
