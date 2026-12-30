import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/filters/fields/choice_filter_chips.dart';
import 'package:shinga/features/search/presentation/widgets/filters/fields/search_match_mode_field.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps large or exclusion-capable selections outside the main filter layout.
class MultiChoiceFilterField extends StatefulWidget {
  /// Uses chips for small positive-only sets and a searchable dialog otherwise.
  const MultiChoiceFilterField({
    required this.field,
    required this.initialValue,
    required this.onChanged,
    super.key,
  });

  /// Options, supported modes and exclusion capability supplied by the source.
  final CatalogSearchField field;

  /// Initially applied selection, copied by each opened chooser.
  final CatalogMultiChoiceValue? initialValue;

  /// Receives only explicitly confirmed selections in the outer draft.
  final ValueChanged<CatalogSearchValue?> onChanged;

  @override
  State<MultiChoiceFilterField> createState() => _MultiChoiceFilterFieldState();
}

class _MultiChoiceFilterFieldState extends State<MultiChoiceFilterField> {
  static const _inlineOptionLimit = 8;
  late CatalogMultiChoiceValue? _value = widget.initialValue;
  late CatalogPositiveMode _matchingMode =
      _value?.positiveMode ?? widget.field.defaultPositiveMode ?? widget.field.positiveModes.first;

  CatalogPositiveMode get _mode => _matchingMode;

  void _change(List<String> included, List<String> excluded, CatalogPositiveMode mode) {
    final value = included.isEmpty && excluded.isEmpty
        ? null
        : CatalogMultiChoiceValue(positiveMode: mode, included: included, excluded: excluded);
    setState(() {
      _value = value;
      _matchingMode = mode;
    });
    widget.onChanged(value);
  }

  Future<void> _choose() async {
    final t = Translations.of(context);
    final field = widget.field;
    var mode = _mode;
    final header = field.positiveModes.length > 1
        ? StatefulBuilder(
            builder: (_, setDialogState) => SearchMatchModeField(
              value: mode,
              onChanged: (value) => setDialogState(() => mode = value),
            ),
          )
        : null;
    if (field.allowExclusion) {
      final selected = await showDialog<Map<Object, SaSelectionIntent>>(
        context: context,
        builder: (_) => SaSearchableIntentDialog<CatalogChoiceOption>(
          items: field.options,
          itemIdBuilder: (option) => option.id,
          itemLabelBuilder: (option) => option.label.resolveLocale(t),
          initialSelection: {
            for (final id in _value?.included ?? const <String>[]) id: SaSelectionIntent.include,
            for (final id in _value?.excluded ?? const <String>[]) id: SaSelectionIntent.exclude,
          },
          title: field.label.resolveLocale(t),
          searchHint: t.search.filters.searchOptions,
          applyText: t.common.done,
          allLabel: t.common.all,
          emptyLabel: t.common.noOptions,
          resetText: t.common.reset,
          closeLabel: t.common.close,
          includedLabel: t.search.filters.selection.included,
          excludedLabel: t.search.filters.selection.excluded,
          includeLabel: t.search.filters.selection.include,
          excludeLabel: t.search.filters.selection.exclude,
          header: header,
        ),
      );
      if (selected == null || !mounted) return;
      _change(
        [
          for (final entry in selected.entries)
            if (entry.value == SaSelectionIntent.include) entry.key as String,
        ],
        [
          for (final entry in selected.entries)
            if (entry.value == SaSelectionIntent.exclude) entry.key as String,
        ],
        mode,
      );
    } else {
      final selected = await showDialog<List<CatalogChoiceOption>>(
        context: context,
        builder: (_) => SaSearchableMultiSelectDialog<CatalogChoiceOption>(
          items: field.options,
          itemIdBuilder: (option) => option.id,
          itemLabelBuilder: (option) => option.label.resolveLocale(t),
          selectedLabel: t.common.selected,
          initialSelectedItems: [
            for (final option in field.options)
              if (_value?.included.contains(option.id) ?? false) option,
          ],
          title: field.label.resolveLocale(t),
          searchHint: t.search.filters.searchOptions,
          applyText: t.common.done,
          allLabel: t.common.all,
          emptyLabel: t.common.noOptions,
          resetText: t.common.reset,
          closeLabel: t.common.close,
          header: header,
        ),
      );
      if (selected == null || !mounted) return;
      _change([for (final option in selected) option.id], const [], mode);
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    final t = Translations.of(context);
    final label = field.label.resolveLocale(t);
    if (!field.allowExclusion && field.options.length <= _inlineOptionLimit) {
      return SaListTile(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s8,
          children: [
            SaText(label, style: AppTextStyle.bodyMedium.emphasized),
            if (field.positiveModes.length > 1)
              SearchMatchModeField(
                value: _mode,
                onChanged: (mode) => _change(_value?.included ?? const [], const [], mode),
              ),
            ChoiceFilterChips(
              options: field.options,
              selected: {...?_value?.included},
              onSelected: (id) {
                final included = {...?_value?.included};
                if (!included.remove(id)) included.add(id);
                _change(included.toList(), const [], _mode);
              },
            ),
          ],
        ),
      );
    }
    String summary(List<String> ids) {
      final names = ids
          .take(2)
          .map((id) => field.options.firstWhere((option) => option.id == id).label.resolveLocale(t))
          .join(', ');
      return ids.length <= 2 ? names : '$names +${ids.length - 2}';
    }

    final included = _value?.included ?? const <String>[];
    final excluded = _value?.excluded ?? const <String>[];
    final lines = [
      if (included.isNotEmpty) summary(included),
      if (excluded.isNotEmpty) '${t.search.filters.selection.excluded}: ${summary(excluded)}',
    ];
    return SaListTile(
      title: SaText(label),
      subtitle: lines.isEmpty ? null : SaText(lines.join('\n')),
      trailing: const SaIcon(icon: AppIcons.forward),
      onTap: _choose,
    );
  }
}
