import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget to display the genres of a title.
class TitleDetailGenres extends StatelessWidget {
  /// Creates a [TitleDetailGenres] widget.
  const TitleDetailGenres({super.key});

  @override
  Widget build(BuildContext context) {
    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.genres),
      headerIcon: const SaIcon(icon: SaIconSource.material(Icons.category)),
      child: SaChipGroup(
        expandButtonLabel: t.titleDetail.common.showMoreChips,
        collapseButtonLabel: t.titleDetail.common.showLessChips,
        maxVisibleChips: 15,
        chips: const [/* Genres */],
      ),
    );
  }
}
