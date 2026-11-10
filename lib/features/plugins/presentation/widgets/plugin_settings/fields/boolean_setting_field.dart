import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits a boolean as an explicit value, including false.
final class BooleanSettingField extends StatelessWidget {
  /// Creates a switch editor.
  const BooleanSettingField({
    required this.value,
    required this.label,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// Current effective value.
  final bool value;

  /// Accessible setting name.
  final String label;

  /// Whether the switch accepts changes.
  final bool enabled;

  /// Publishes the new value.
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return SaSwitchListTile(
      value: value,
      enabled: enabled,
      onChanged: onChanged,
      title: SaText(value ? t.common.yes : t.common.no, style: AppTextStyle.bodyL),
      checkedColor: context.colors.surfaceContainerHigh,
      uncheckedColor: context.colors.surfaceContainerHigh,
    );
  }
}
