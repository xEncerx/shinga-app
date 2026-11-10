import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocalizedText;
import 'package:shinga/i18n/extensions/locale_extensions.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget to display the genres of a title.
class TitleDetailGenres extends StatelessWidget {
  /// Creates a [TitleDetailGenres] widget.
  const TitleDetailGenres({required this.genres, super.key});

  /// Localized genres supplied by the parent.
  final List<LocalizedText> genres;

  @override
  Widget build(BuildContext context) {
    if (genres.isEmpty) return const SizedBox.shrink();
    final t = Translations.of(context);

    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.genres),
      headerIcon: const SaIcon(icon: SaIconSource.material(Icons.category)),
      child: SaChipGroup(
        expandButtonLabel: t.titleDetail.common.showMoreChips,
        collapseButtonLabel: t.titleDetail.common.showLessChips,
        maxVisibleChips: 15,
        chips: [
          for (final genre in genres) SaChip(label: genre.resolveLocale(t)),
        ],
      ),
    );
  }
}
