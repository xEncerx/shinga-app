import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Layout for narrow (mobile) screens.
///
/// Displays a [BottomNavigationBar] for tab switching.
class HomeNarrowLayout extends StatelessWidget {
  /// Creates a [HomeNarrowLayout] widget.
  const HomeNarrowLayout({required this.selectedIndex, required this.onSelected, super.key});

  /// Active tab index.
  final int selectedIndex;

  /// Selects or reselects a tab.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return BottomNavigationBar(
      type: BottomNavigationBarType.fixed,
      currentIndex: selectedIndex,
      onTap: onSelected,
      items: [
        BottomNavigationBarItem(
          icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.home07)),
          label: t.home.title,
        ),
        BottomNavigationBarItem(
          icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.favouriteCircle)),
          label: t.library.screen.title,
        ),
        BottomNavigationBarItem(
          icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.puzzle)),
          label: t.plugins.title,
        ),
        BottomNavigationBarItem(
          icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.settings02)),
          label: t.settings.sectionName,
        ),
      ],
    );
  }
}
