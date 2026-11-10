import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Presents small source-owned option sets without dropdown navigation.
class ChoiceFilterChips extends StatelessWidget {
  /// Creates a horizontally scrollable, keyboard-accessible option row.
  const ChoiceFilterChips({
    required this.options,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// Options in the source's declared order.
  final List<CatalogChoiceOption> options;

  /// Selected source-local identities.
  final Set<String> selected;

  /// Toggles the selected option in its owning field.
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: AppSpacing.xs,
      children: [
        for (final option in options)
          SaChip(
            label: option.label.resolveLocale(Translations.of(context)),
            leadingIcon: selected.contains(option.id)
                ? const SaIconSource.material(Icons.check)
                : null,
            onTap: () => onSelected(option.id),
          ),
      ],
    ),
  );
}
