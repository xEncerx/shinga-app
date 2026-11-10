import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocalizedText;
import 'package:shinga/i18n/extensions/locale_extensions.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget that displays the categories of a title.
class TitleDetailCategories extends StatelessWidget {
  /// Creates a [TitleDetailCategories] widget.
  const TitleDetailCategories({required this.categories, super.key});

  /// Localized categories supplied by the parent.
  final List<LocalizedText> categories;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final t = Translations.of(context);

    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.categories),
      headerIcon: const SaIcon(
        icon: SaIconSource.huge(HugeIconsStrokeRounded.maskTheater02),
      ),
      child: SaChipGroup(
        expandButtonLabel: t.titleDetail.common.showMoreChips,
        collapseButtonLabel: t.titleDetail.common.showLessChips,
        maxVisibleChips: 15,
        chips: [
          for (final category in categories) SaChip(label: category.resolveLocale(t)),
        ],
      ),
    );
  }
}
