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
    return Row(
      spacing: AppSpacing.s,
      children: [
        Expanded(
          child: SaDropdown<String>(
            labelText: t.search.filters.sort,
            value: definition?.id ?? '',
            items: [
              SaDropdownItem(value: '', label: SaText(t.search.filters.unset)),
              for (final sort in widget.definitions)
                SaDropdownItem(
                  value: sort.id,
                  label: SaText(sort.label.resolveLocale(t)),
                ),
            ],
            onChanged: (id) {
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
          ),
        ),
        IconButton(
          tooltip: ascending ? t.search.filters.ascending : t.search.filters.descending,
          onPressed: definition == null || definition.directions.length < 2
              ? null
              : () {
                  final index = definition.directions.indexOf(_value!.direction);
                  _change(
                    CatalogSortSelection(
                      definition.id,
                      definition.directions[(index + 1) % definition.directions.length],
                    ),
                  );
                },
          icon: AnimatedCrossFade(
            crossFadeState: ascending ? CrossFadeState.showFirst : CrossFadeState.showSecond,
            firstChild: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.chartUp)),
            secondChild: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.chartDown)),
            duration: const Duration(milliseconds: 200),
          ),
        ),
      ],
    );
  }
}
