import 'package:auto_route/auto_route.dart';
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
    if (!form.validate()) return;
    form.save();
    context.router.pop(CatalogSearchInput(values: _values, sort: _sort));
  }

  Widget _field(CatalogSearchField field) {
    final value = _initial[field.id];
    void change(CatalogSearchValue? value) => _set(field.id, value);
    final key = ValueKey(field.id);
    return switch (field.kind) {
      CatalogSearchFieldKind.text => TextFilterField(
        key: key,
        field: field,
        initialValue: value as CatalogTextValue?,
        onSaved: change,
      ),
      CatalogSearchFieldKind.number || CatalogSearchFieldKind.range => NumericFilterField(
        key: key,
        field: field,
        initialValue: value,
        onSaved: change,
      ),
      CatalogSearchFieldKind.boolean => BooleanFilterField(
        key: key,
        field: field,
        initialValue: value as CatalogBooleanValue?,
        onChanged: change,
      ),
      CatalogSearchFieldKind.singleChoice => SingleChoiceFilterField(
        key: key,
        field: field,
        initialValue: value as CatalogSingleChoiceValue?,
        onChanged: change,
      ),
      CatalogSearchFieldKind.multiChoice => MultiChoiceFilterField(
        key: key,
        field: field,
        initialValue: value as CatalogMultiChoiceValue?,
        onChanged: change,
      ),
    };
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
          spacing: AppSpacing.m,
          children: [
            for (final section in widget.schema.sections)
              if (section.advanced)
                ExpansionTile(
                  title: SaText(
                    section.label.resolveLocale(t),
                    style: AppTextStyle.title,
                  ),
                  maintainState: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.s),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpacing.m,
                        children: section.fields.map(_field).toList(),
                      ),
                    ),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.s,
                  children: [
                    SaText(
                      section.label.resolveLocale(t),
                      style: AppTextStyle.title,
                    ),
                    ...section.fields.map(_field),
                  ],
                ),
            if (widget.schema.sorts.isNotEmpty)
              SortFilterField(
                definitions: widget.schema.sorts,
                initialValue: _sort,
                onChanged: (sort) => _sort = sort,
              ),
          ],
        ),
        actions: [
          SaTextButton(onPressed: _reset, child: SaText(t.common.reset)),
          Expanded(
            child: Builder(
              builder: (formContext) => SaPrimaryButton(
                onPressed: () => _apply(formContext),
                child: SaText(t.common.apply),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
