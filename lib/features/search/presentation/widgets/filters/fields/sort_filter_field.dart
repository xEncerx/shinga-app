import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps sorting controls independent from the rest of the filter form.
class SortFilterField extends StatefulWidget {
  /// Creates a sort picker with an adjacent direction action.
  const SortFilterField({
    required this.definitions,
    required this.initialValue,
    required this.onChanged,
    super.key,
  });

  /// Ordered source definitions with their supported directions.
  final List<CatalogSortDefinition> definitions;

  /// Explicitly applied ordering, if any.
  final CatalogSortSelection? initialValue;

  /// Publishes ordering only to the modal draft.
  final ValueChanged<CatalogSortSelection?> onChanged;

  @override
  State<SortFilterField> createState() => _SortFilterFieldState();
}

class _SortFilterFieldState extends State<SortFilterField> {
  late CatalogSortSelection? _value = widget.initialValue;

  void _change(CatalogSortSelection? value) {
    setState(() => _value = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final definition = widget.definitions.where((sort) => sort.id == _value?.id).firstOrNull;
    final direction = _value?.direction ?? CatalogSortDirection.ascending;
    final ascending = direction == CatalogSortDirection.ascending;
    return SaListTile.standalone(
      title: SaText(t.search.filters.sort),
      subtitle: definition == null
          ? null
          : SaText(
              '${definition.label.resolveLocale(t)} · ${ascending ? t.search.filters.ascending : t.search.filters.descending}',
            ),
      onTap: () async {
        final labels = {
          for (final sort in widget.definitions) sort.id: sort.label.resolveLocale(t),
        };
        final id = await showDialog<String>(
          context: context,
          builder: (_) => SaRadioDialog<String>(
            title: t.search.filters.sort,
            items: ['', ...labels.keys],
            value: definition?.id ?? '',
            label: (id) => labels[id] ?? t.search.filters.unset,
            cancelLabel: t.common.cancel,
          ),
        );
        if (!mounted || id == null) return;
        final sort = widget.definitions.where((sort) => sort.id == id).firstOrNull;
        _change(
          sort == null
              ? null
              : CatalogSortSelection(
                  sort.id,
                  sort.directions.contains(direction) ? direction : sort.directions.first,
                ),
        );
      },
      trailing: definition == null || definition.directions.length < 2
          ? const SaIcon(icon: AppIcons.expand)
          : SaIconButton.standard(
              tooltip: ascending ? t.search.filters.descending : t.search.filters.ascending,
              onPressed: () => _change(
                CatalogSortSelection(
                  definition.id,
                  ascending ? CatalogSortDirection.descending : CatalogSortDirection.ascending,
                ),
              ),
              icon: ascending
                  ? const SaIconSource.huge(HugeIconsStrokeRounded.chartUp)
                  : const SaIconSource.huge(HugeIconsStrokeRounded.chartDown),
            ),
    );
  }
}
