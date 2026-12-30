import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/filters/fields/choice_filter_chips.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Allows a single option to be selected or cleared by tapping its chip.
class SingleChoiceFilterField extends StatefulWidget {
  /// Creates a source-ordered chip editor.
  const SingleChoiceFilterField({
    required this.field,
    required this.initialValue,
    required this.onChanged,
    super.key,
  });

  /// Source-owned options and label.
  final CatalogSearchField field;

  /// Initially applied option, if any.
  final CatalogSingleChoiceValue? initialValue;

  /// Publishes only to the modal draft.
  final ValueChanged<CatalogSearchValue?> onChanged;

  @override
  State<SingleChoiceFilterField> createState() => _SingleChoiceFilterFieldState();
}

class _SingleChoiceFilterFieldState extends State<SingleChoiceFilterField> {
  late String? _selected = widget.initialValue?.optionId;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final options = widget.field.options;
    final label = widget.field.label.resolveLocale(t);
    if (options.length <= 8) {
      return SaListTile(
        title: SaText(label),
        subtitle: ChoiceFilterChips(
          options: options,
          selected: {?_selected},
          onSelected: (id) => _change(_selected == id ? null : id),
        ),
      );
    }
    final labels = {for (final option in options) option.id: option.label.resolveLocale(t)};
    return SaListTile(
      title: SaText(label),
      subtitle: labels[_selected] == null ? null : SaText(labels[_selected]!),
      trailing: const SaIcon(icon: AppIcons.forward),
      onTap: () async {
        final result = await showDialog<String>(
          context: context,
          builder: (_) => SaRadioDialog<String>(
            title: label,
            items: ['', ...labels.keys],
            value: _selected ?? '',
            label: (id) => labels[id] ?? t.search.filters.unset,
            cancelLabel: t.common.cancel,
          ),
        );
        if (mounted && result != null) _change(result.isEmpty ? null : result);
      },
    );
  }

  void _change(String? id) {
    setState(() => _selected = id);
    widget.onChanged(id == null ? null : CatalogSingleChoiceValue(id));
  }
}
