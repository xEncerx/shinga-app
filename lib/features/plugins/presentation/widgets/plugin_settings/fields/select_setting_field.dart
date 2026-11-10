import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays option labels while preserving their stable manifest values.
final class SelectSettingField extends StatelessWidget {
  /// Creates a single-choice editor.
  const SelectSettingField({
    required this.options,
    required this.value,
    required this.label,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// Available options in manifest order.
  final List<PluginSettingOption> options;

  /// Current stable option value.
  final String? value;

  /// Accessible setting name.
  final String label;

  /// Whether selection is allowed.
  final bool enabled;

  /// Publishes one stable option value.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SaDropdown<String>(
    value: value,
    enabled: enabled,
    hintText: Translations.of(context).plugins.settings.select,
    items: [
      for (final option in options)
        SaDropdownItem(
          value: option.value,
          label: SaText(option.label.resolveLocale(Translations.of(context))),
        ),
    ],
    onChanged: (selected) {
      if (selected != null) onChanged(selected);
    },
  );
}
