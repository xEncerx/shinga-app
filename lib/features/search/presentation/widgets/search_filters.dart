import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/filters/fields/fields.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Publishes a modal draft while individual fields own their editing state.
class SearchFilters extends StatefulWidget {
  /// Defaults initialize only the first draft, never active search requests.
  const SearchFilters({
    required this.schema,
    required this.applied,
    required this.initialDefaults,
    super.key,
  });

  /// Ordered source-owned field and sort declarations.
  final CatalogSearchSchema schema;

  /// Last explicitly applied selections.
  final CatalogSearchInput applied;

  /// Initializes the first draft UI only.
  final bool initialDefaults;

  @override
  State<SearchFilters> createState() => _SearchFiltersState();
}

class _SearchFiltersState extends State<SearchFilters> {
  late Map<String, CatalogSearchValue> _initial = {
    if (widget.initialDefaults)
      for (final section in widget.schema.sections)
        for (final field in section.fields)
          if (field.defaultValue != null) field.id: field.defaultValue!,
    ...widget.applied.values,
  };
  late final _values = Map<String, CatalogSearchValue>.of(_initial);
  late CatalogSortSelection? _sort = widget.applied.sort;
  int _draftRevision = 0;

  void _set(String id, CatalogSearchValue? value) {
    if (value == null) {
      _values.remove(id);
    } else {
      _values[id] = value;
    }
  }

  void _reset() => setState(() {
    _initial = {};
    _values.clear();
    _sort = null;
    // Replace the draft once, disposing old editors instead of restoring defaults.
    _draftRevision++;
  });

  void _apply(BuildContext formContext) {
    final form = Form.of(formContext);
    final invalid = form.validateGranularly();
    if (invalid.isNotEmpty) {
      final target = invalid.first.context;
      ExpansibleController.maybeOf(target)?.expand();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (target.mounted) {
          Scrollable.ensureVisible(
            target,
            alignment: .3,
            duration: AppMotion.feedback(target),
            curve: AppMotion.curve,
          );
        }
      });
      return;
    }
    form.save();
    Navigator.of(context).pop(CatalogSearchInput(values: _values, sort: _sort));
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Form(
      key: ValueKey(_draftRevision),
      child: SaAdaptiveSurface(
        title: t.search.filters.title,
        closeLabel: t.common.close,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s12,
          children: [
            for (final section in widget.schema.sections)
              if (section.fields.isNotEmpty)
                _FilterSection(section: section, initial: _initial, onChanged: _set),
            if (widget.schema.sorts.isNotEmpty)
              SortFilterField(
                definitions: widget.schema.sorts,
                initialValue: _sort,
                onChanged: (sort) => _sort = sort,
              ),
          ],
        ),
        actions: [
          SaButton.text(onPressed: _reset, label: SaText(t.common.reset)),
          Builder(
            builder: (formContext) => SaButton.filled(
              onPressed: () => _apply(formContext),
              label: SaText(t.common.apply),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({required this.section, required this.initial, required this.onChanged});

  final CatalogSearchSection section;
  final Map<String, CatalogSearchValue> initial;
  final void Function(String, CatalogSearchValue?) onChanged;

  @override
  Widget build(BuildContext context) {
    final title = SaText(section.label.resolveLocale(Translations.of(context)));
    final group = SaListGroup(
      children: [
        for (final field in section.fields)
          _FilterRow(
            key: ValueKey(field.id),
            field: field,
            value: initial[field.id],
            change: (value) => onChanged(field.id, value),
          ),
      ],
    );
    if (!section.advanced) return SaSection(title: title, child: group);
    return SaExpansionTile(
      title: title,
      maintainState: true,
      initiallyExpanded: section.fields.any((field) => initial.containsKey(field.id)),
      children: [group],
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.field, required this.value, required this.change, super.key});

  final CatalogSearchField field;
  final CatalogSearchValue? value;
  final ValueChanged<CatalogSearchValue?> change;

  @override
  Widget build(BuildContext context) => switch (field.kind) {
    CatalogSearchFieldKind.text => TextFilterField(
      field: field,
      initialValue: value as CatalogTextValue?,
      onSaved: change,
    ),
    CatalogSearchFieldKind.number || CatalogSearchFieldKind.range => NumericFilterField(
      field: field,
      initialValue: value,
      onSaved: change,
    ),
    CatalogSearchFieldKind.boolean => SaListTile(
      title: BooleanFilterField(
        field: field,
        initialValue: value as CatalogBooleanValue?,
        onChanged: change,
      ),
    ),
    CatalogSearchFieldKind.singleChoice => SingleChoiceFilterField(
      field: field,
      initialValue: value as CatalogSingleChoiceValue?,
      onChanged: change,
    ),
    CatalogSearchFieldKind.multiChoice => MultiChoiceFilterField(
      field: field,
      initialValue: value as CatalogMultiChoiceValue?,
      onChanged: change,
    ),
  };
}
