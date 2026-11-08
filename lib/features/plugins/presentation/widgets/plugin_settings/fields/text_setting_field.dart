import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits plain manifest text without treating an empty string as absence.
final class TextSettingField extends StatelessWidget {
  /// Creates an immediately visible text editor.
  const TextSettingField({
    required this.controller,
    required this.label,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// Private draft owned by the enclosing form.
  final TextEditingController controller;

  /// Accessible name of the editor.
  final String label;

  /// Whether the draft can be edited.
  final bool enabled;

  /// Publishes user edits only.
  final ValueChanged<String> onChanged;
  
  @override
  Widget build(BuildContext context) => SaFormTextField(
    controller: controller,
    enabled: enabled,
    onChanged: onChanged,
  );
}
