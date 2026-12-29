import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget to display the genres of a title.
class TitleDetailGenres extends StatelessWidget {
  /// Creates a [TitleDetailGenres] widget.
  const TitleDetailGenres({required this.genres, super.key});

  /// Localized genres supplied by the parent.
  final List<String> genres;

  @override
  Widget build(BuildContext context) {
    if (genres.isEmpty) return const SizedBox.shrink();
    final t = Translations.of(context);

    return SaSection(
      title: SaText(t.titleDetail.genres),
      icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.tags)),
      child: SaChipGroup(
        expandButtonLabel: t.titleDetail.common.showMoreChips,
        collapseButtonLabel: t.titleDetail.common.showLessChips,
        maxVisibleChips: 15,
        chips: [
          for (final genre in genres) SaChip(label: genre),
        ],
      ),
    );
  }
}
