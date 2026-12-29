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

/// A checkbox tile mapping neutral, excluded and included filter intents.
///
/// False is neutral, null is excluded, and true is included. Without an
/// exclusion label the underlying checkbox remains two-state.
class SaIntentSwitchListTile extends StatelessWidget {
  /// Creates a controlled intent tile with caller-provided state labels.
  const SaIntentSwitchListTile({
    required this.value,
    required this.title,
    required this.neutralLabel,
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

  /// Label for the unconstrained state.
  final String neutralLabel;

  /// Label for the included state.
  final String includeLabel;

  /// Label for the excluded state; null disables tristate selection.
  final String? excludeLabel;

  /// Publishes a new controlled value; null disables the checkbox tile.
  final ValueChanged<SaSelectionIntent>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = switch (value) {
      SaSelectionIntent.neutral => neutralLabel,
      SaSelectionIntent.exclude => excludeLabel!,
      SaSelectionIntent.include => includeLabel,
    };
    return SaCheckboxListTile(
      value: switch (value) {
        SaSelectionIntent.neutral => false,
        SaSelectionIntent.exclude => null,
        SaSelectionIntent.include => true,
      },
      tristate: excludeLabel != null,
      title: SaText(title),
      subtitle: SaText(label),
      onChanged: onChanged == null
          ? null
          : (checked) => onChanged!(switch (checked) {
              false => SaSelectionIntent.neutral,
              null => SaSelectionIntent.exclude,
              true => SaSelectionIntent.include,
            }),
    );
  }
}
