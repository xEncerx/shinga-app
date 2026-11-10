import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget to display the authors of a title.
class TitleDetailAuthors extends StatelessWidget {
  /// Creates a [TitleDetailAuthors] widget.
  const TitleDetailAuthors({required this.authors, super.key});

  /// Author names supplied by the parent.
  final List<String> authors;

  @override
  Widget build(BuildContext context) {
    if (authors.isEmpty) return const SizedBox.shrink();
    final t = Translations.of(context);

    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.authors),
      headerIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.user)),
      child: SaChipGroup(
        expandButtonLabel: t.titleDetail.common.showMoreChips,
        collapseButtonLabel: t.titleDetail.common.showLessChips,
        chips: [for (final author in authors) SaChip(label: author)],
      ),
    );
  }
}
