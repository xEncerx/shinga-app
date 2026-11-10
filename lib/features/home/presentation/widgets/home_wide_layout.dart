import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Layout for wide (tablet and desktop) screens.
///
/// Displays a [SaSideBar] for tab switching. The sidebar expands
/// when the breakpoint is larger than TABLET.
class HomeWideLayout extends StatelessWidget {
  /// Creates a [HomeWideLayout] widget.
  const HomeWideLayout({required this.selectedIndex, required this.onSelected, super.key});

  /// Active tab index.
  final int selectedIndex;

  /// Selects or reselects a tab.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaSideBar(
      currentIndex: selectedIndex,
      onTap: onSelected,
      items: [
        SaSidebarItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.home07),
          label: t.home.title,
        ),
        SaSidebarItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.favouriteCircle),
          label: t.library.screen.title,
        ),
        SaSidebarItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.puzzle),
          label: t.plugins.title,
        ),
        SaSidebarItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.settings02),
          label: t.settings.sectionName,
        ),
      ],
      extended: context.isDesktop,
    );
  }
}
