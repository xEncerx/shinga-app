import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Explicit filter intent mapped to checkbox states by its presentation.
enum SaSelectionIntent {
  /// No constraint for this identity.
  neutral,

  /// Require/include this identity.
  include,

  /// Reject/exclude this identity.
  exclude,
}

/// Direct include/exclude toggles, or a checkbox when exclusion is unavailable.
class SaIntentSwitchListTile extends StatelessWidget {
  /// Creates a controlled intent tile with caller-provided state labels.
  const SaIntentSwitchListTile({
    required this.value,
    required this.title,
    required this.includeLabel,
    required this.onChanged,
    this.excludeLabel,
    super.key,
  }) : assert(
         excludeLabel != null || value != SaSelectionIntent.exclude,
         'An excluded value requires tristate selection to be available.',
       );

  /// The current explicit selection state.
  final SaSelectionIntent value;

  /// Accessible item name displayed beside the switch.
  final String title;

  /// Label for the included state.
  final String includeLabel;

  /// Label for the excluded state; null disables tristate selection.
  final String? excludeLabel;

  /// Publishes a new controlled value; null disables the checkbox tile.
  final ValueChanged<SaSelectionIntent>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    final exclude = excludeLabel;
    final included = value == SaSelectionIntent.include;
    if (exclude == null) {
      return SaCheckboxListTile(
        title: SaText(title),
        value: included,
        enabled: change != null,
        onChanged: change == null
            ? null
            : (checked) =>
                  change(checked == true ? SaSelectionIntent.include : SaSelectionIntent.neutral),
      );
    }
    VoidCallback? toggle(SaSelectionIntent intent) =>
        change == null ? null : () => change(intent == value ? SaSelectionIntent.neutral : intent);
    final excluded = value == SaSelectionIntent.exclude;
    final includeButton = included ? SaIconButton.filled : SaIconButton.outlined;
    final excludeButton = excluded ? SaIconButton.filled : SaIconButton.outlined;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: toggle(SaSelectionIntent.include),
            excludeFromSemantics: true,
            canRequestFocus: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.s16,
                horizontal: AppSpacing.s8,
              ),
              child: SaText(title, style: AppTextStyle.bodyLarge),
            ),
          ),
        ),
        SaButtonGroup.connected(
          children: [
            includeButton(
              icon: AppIcons.add,
              size: SaButtonSize.medium,
              isSelected: included,
              tooltip: '$includeLabel: $title',
              onPressed: toggle(SaSelectionIntent.include),
            ),
            excludeButton(
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.minusSign),
              size: SaButtonSize.medium,
              isSelected: excluded,
              tooltip: '$exclude: $title',
              tone: excluded ? SaButtonTone.destructive : SaButtonTone.normal,
              onPressed: toggle(SaSelectionIntent.exclude),
            ),
          ],
        ),
      ],
    );
  }
}
