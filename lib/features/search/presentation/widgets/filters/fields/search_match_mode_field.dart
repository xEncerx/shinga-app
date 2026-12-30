import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Positive choices alone participate in this matching policy.
class SearchMatchModeField extends StatelessWidget {
  /// Only shown when both modes are offered by the source.
  const SearchMatchModeField({required this.value, required this.onChanged, super.key});

  /// Current positive policy.
  final CatalogPositiveMode value;

  /// Publishes to the active editor only.
  final ValueChanged<CatalogPositiveMode> onChanged;
  @override
  Widget build(BuildContext context) {
    final modes = Translations.of(context).search.filters.matchModes;
    return LayoutBuilder(
      builder: (context, constraints) => SegmentedButton<CatalogPositiveMode>(
        direction: constraints.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 22
            ? Axis.vertical
            : Axis.horizontal,
        showSelectedIcon: false,
        selected: {value},
        onSelectionChanged: (selected) => onChanged(selected.single),
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: context.colors.primary,
          selectedForegroundColor: context.colors.onPrimary,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s12),
        ),
        segments: [
          ButtonSegment(
            value: CatalogPositiveMode.any,
            label: SaText(modes.any, textAlign: TextAlign.center),
          ),
          ButtonSegment(
            value: CatalogPositiveMode.all,
            label: SaText(modes.all, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
