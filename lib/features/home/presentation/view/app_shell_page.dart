import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/home/presentation/widgets/home_narrow_layout.dart';
import 'package:shinga/features/home/presentation/widgets/home_wide_layout.dart';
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

        void selectTab(int index) {
          if (index == tabsRouter.activeIndex) {
            tabsRouter.stackRouterOfIndex(index)?.popUntilRoot();
          } else {
            tabsRouter.setActiveIndex(index);
          }
        }

        return HomeAdaptiveShell(
          wide: MediaQuery.sizeOf(context).shortestSide >= AppBreakpoints.tablet,
          wideNavigation: HomeWideLayout(
            selectedIndex: tabsRouter.activeIndex,
            onSelected: selectTab,
          ),
          narrowNavigation: HomeNarrowLayout(
            selectedIndex: tabsRouter.activeIndex,
            onSelected: selectTab,
          ),
          child: child,
        );
      },
    );
  }
}

/// Keeps the active route at a stable element position across layout changes.
class HomeAdaptiveShell extends StatelessWidget {
  /// Composes both navigation variants around a stable active route.
  const HomeAdaptiveShell({
    required this.wide,
    required this.wideNavigation,
    required this.narrowNavigation,
    required this.child,
    this.wideNavigationInset = 96,
    super.key,
  });

  /// Whether the wide navigation is shown.
  final bool wide;

  /// Navigation used in wide layouts.
  final Widget wideNavigation;

  /// Navigation used in narrow layouts.
  final Widget narrowNavigation;

  /// Horizontal space reserved for wide navigation.
  final double wideNavigationInset;

  /// Active routed content.
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBody: true,
    body: Builder(
      builder: (context) {
        return SaNavigationInset(
          bottom: wide ? 0.0 : MediaQuery.paddingOf(context).bottom,
          leading: wide ? wideNavigationInset : 0.0,
          child: Row(
            children: [
              if (wide)
                SizedBox(
                  width: wideNavigationInset,
                  child: SafeArea(
                    right: false,
                    child: Center(child: wideNavigation),
                  ),
                ),
              Expanded(child: child),
            ],
          ),
        );
      },
    ),
    bottomNavigationBar: wide ? null : narrowNavigation,
  );
}
