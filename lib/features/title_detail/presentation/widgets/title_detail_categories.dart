import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget that displays the categories of a title.
class TitleDetailCategories extends StatelessWidget {
  /// Creates a [TitleDetailCategories] widget.
  const TitleDetailCategories({super.key});

  @override
  Widget build(BuildContext context) {
    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.categories),
      headerIcon: const SaIcon(
        icon: SaIconSource.huge(HugeIconsStrokeRounded.maskTheater02),
      ),
      child: SaChipGroup(
        expandButtonLabel: t.titleDetail.common.showMoreChips,
        collapseButtonLabel: t.titleDetail.common.showLessChips,
        maxVisibleChips: 15,
        chips: const [/* Categories */],
      ),
    );
  }
}
