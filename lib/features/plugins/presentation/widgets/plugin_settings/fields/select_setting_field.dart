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
    required this.title,
    required this.trailing,
    required this.value,
    required this.label,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// Available options in manifest order.
  final List<PluginSettingOption> options;

  /// Name and help.
  final Widget title;

  /// Contextual actions and disclosure.
  final Widget trailing;

  /// Current stable option value.
  final String? value;

  /// Accessible setting name.
  final String label;

  /// Whether selection is allowed.
  final bool enabled;

  /// Publishes one stable option value.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final labels = {for (final option in options) option.value: option.label.resolveLocale(t)};
    return SaListTile(
      title: title,
      enabled: enabled,
      subtitle: SaText(labels[value] ?? t.plugins.settings.select),
      trailing: trailing,
      onTap: enabled
          ? () async {
              final selected = await showDialog<String>(
                context: context,
                builder: (_) => SaRadioDialog<String>(
                  title: label,
                  items: labels.keys.toList(),
                  label: (id) => labels[id]!,
                  value: value,
                  cancelLabel: t.common.cancel,
                ),
              );
              if (context.mounted && selected != null) onChanged(selected);
            }
          : null,
    );
  }
}
