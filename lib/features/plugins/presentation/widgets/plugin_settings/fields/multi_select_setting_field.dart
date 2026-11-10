import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps large option sets in a searchable, explicitly confirmed dialog.
final class MultiSelectSettingField extends StatelessWidget {
  /// Creates a compact multi-choice editor.
  const MultiSelectSettingField({
    required this.options,
    required this.value,
    required this.label,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  /// Available manifest options.
  final List<PluginSettingOption> options;

  /// Stable selected values in selection order.
  final List<String> value;

  /// Accessible setting name and dialog title.
  final String label;

  /// Whether the chooser can open.
  final bool enabled;

  /// Publishes only an explicitly applied selection.
  final ValueChanged<List<String>> onChanged;

  Future<void> _choose(BuildContext context) async {
    final t = Translations.of(context);
    final byValue = {for (final option in options) option.value: option};
    final selected = await showDialog<List<PluginSettingOption>>(
      context: context,
      builder: (_) => SaSearchableMultiSelectDialog<PluginSettingOption>(
        items: options,
        initialSelectedItems: [for (final id in value) ?byValue[id]],
        itemIdBuilder: (option) => option.value,
        itemLabelBuilder: (option) => option.label.resolveLocale(Translations.of(context)),
        title: label,
        searchHint: t.plugins.settings.search,
        applyText: t.common.apply,
        resetText: t.common.reset,
        closeLabel: t.common.close,
      ),
    );
    if (selected != null && context.mounted) {
      onChanged([for (final option in selected) option.value]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.settings;
    final selected = options.where((option) => value.contains(option.value)).toList();
    final summary = selected.length <= 2
        ? selected.map((option) => option.label.resolveLocale(Translations.of(context))).join(', ')
        : t.selected(count: selected.length);

    return SaListTile(
      enabled: enabled,
      onTap: enabled ? () => _choose(context) : null,
      tileColor: context.colors.surfaceContainerHigh,
      contentPadding: const EdgeInsets.all(AppSpacing.m),
      title: SaText(summary.isEmpty ? t.select : summary, style: AppTextStyle.bodyL),
      trailing: const SaIcon(icon: SaIconSource.material(Icons.expand_more)),
    );
  }
}
