import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Optional boolean choice; null, false, and true have separate labeled actions.
class SaOptionalBooleanSelector extends StatelessWidget {
  /// Creates a controlled optional boolean selector.
  const SaOptionalBooleanSelector({
    required this.value,
    required this.unsetLabel,
    required this.falseLabel,
    required this.trueLabel,
    required this.onChanged,
    super.key,
  });

  /// Selected boolean, or null for no constraint.
  final bool? value;

  /// Unset label.
  final String unsetLabel;

  /// False label.
  final String falseLabel;

  /// True label.
  final String trueLabel;

  /// Controlled change callback; null disables all options.
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.s8,
    runSpacing: AppSpacing.s8,
    children: [
      for (final option in <(bool?, String)>[
        (null, unsetLabel),
        (false, falseLabel),
        (true, trueLabel),
      ])
        ChoiceChip(
          label: SaText(option.$2, style: AppTextStyle.bodyMedium),
          selected: value == option.$1,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onSelected: onChanged == null ? null : (_) => onChanged!(option.$1),
        ),
    ],
  );
}
