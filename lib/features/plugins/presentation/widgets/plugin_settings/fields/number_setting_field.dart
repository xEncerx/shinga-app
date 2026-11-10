import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Retains incomplete numeric input until the user corrects or resets it.
final class NumberSettingField extends StatelessWidget {
  /// Creates a finite-number editor using the toolkit parser.
  const NumberSettingField({
    required this.controller,
    required this.label,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// Unformatted numeric draft.
  final TextEditingController controller;

  /// Accessible name of the editor.
  final String label;

  /// Whether editing is allowed.
  final bool enabled;

  /// Reports every edit, including incomplete values.
  final ValueChanged<SaNumericDraft> onChanged;

  @override
  Widget build(BuildContext context) => SaNumericField(
    controller: controller,
    label: '',
    enabled: enabled,
    invalidText: Translations.of(context).plugins.settings.invalidValue,
    onChanged: onChanged,
  );
}
