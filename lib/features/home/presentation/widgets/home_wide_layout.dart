import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/synchronization/synchronization.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Layout for wide (tablet and desktop) screens.
///
/// Displays a compact icon-only [SaNavigationRail] for tab switching,
/// centered vertically in a reserved leading column.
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

    return SaNavigationRail(
      selectedIndex: selectedIndex,
      onSelected: onSelected,
      showSelectedLabel: false,
      style: const SaNavigationStyle(
        margin:  EdgeInsets.fromLTRB(AppSpacing.m, AppSpacing.m, 0, AppSpacing.m)
      ),
      items: [
        SaNavigationItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.home07),
          label: t.home.title,
        ),
        SaNavigationItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.favouriteCircle),
          label: t.library.screen.title,
        ),
        SaNavigationItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.puzzle),
          label: t.plugins.title,
        ),
        SaNavigationItem(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.settings02),
          label: t.settings.sectionName,
          decorateIcon: (icon) => SyncConflictBadge(child: icon),
        ),
      ],
    );
  }
}
