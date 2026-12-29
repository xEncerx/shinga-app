import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/filters/fields/optional_filter_field.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Retains numeric controllers while only this field animates and rebuilds.
class NumericFilterField extends StatefulWidget {
  /// Creates a scalar or independently bounded range editor.
  const NumericFilterField({
    required this.field,
    required this.initialValue,
    required this.onSaved,
    super.key,
  });

  /// Number or range declaration; domain validation owns its numeric bounds.
  final CatalogSearchField field;

  /// Initially applied numeric selection, if any.
  final CatalogSearchValue? initialValue;

  /// Receives a validated lexical value only on form publication.
  final ValueChanged<CatalogSearchValue?> onSaved;

  @override
  State<NumericFilterField> createState() => _NumericFilterFieldState();
}

class _NumericFilterFieldState extends State<NumericFilterField> {
  late final bool _range = widget.field.kind == CatalogSearchFieldKind.range;
  late bool _enabled = widget.initialValue != null;
  late final _first = TextEditingController(
    text: switch (widget.initialValue) {
      CatalogNumberValue(:final value) => '$value',
      CatalogRangeValue(:final min?) => '$min',
      _ => '',
    },
  );
  late final _last = TextEditingController(
    text: switch (widget.initialValue) {
      CatalogRangeValue(:final max?) => '$max',
      _ => '',
    },
  );

  bool _invalid(TextEditingController controller, {bool required = false}) {
    final text = controller.text.trim();
    if (text.isEmpty) return required;
    final value = num.tryParse(text);
    return value == null || !value.isFinite;
  }

  CatalogSearchValue? _value() {
    if (!_enabled) return null;
    if (!_range) return CatalogNumberValue(num.parse(_first.text.trim()));
    return CatalogRangeValue(
      min: num.tryParse(_first.text.trim()),
      max: num.tryParse(_last.text.trim()),
    );
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return FormField<void>(
      validator: (_) =>
          _enabled && (_invalid(_first, required: !_range) || (_range && _invalid(_last)))
          ? t.search.filters.invalidNumber
          : null,
      onSaved: (_) => widget.onSaved(_value()),
      builder: (state) {
        Widget input(TextEditingController controller, {String? hint}) => SaTextField(
          controller: controller,
          hintText: hint,
          keyboardType: TextInputType.numberWithOptions(
            decimal: !widget.field.integerOnly,
            signed: widget.field.min == null || widget.field.min! < 0,
          ),
          errorText: state.hasError && _invalid(controller, required: !_range)
              ? state.errorText
              : null,
        );
        return OptionalFilterField(
          label: widget.field.label.resolveLocale(t),
          enabled: _enabled,
          onChanged: (enabled) => setState(() => _enabled = enabled),
          child: _range
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.s8,
                  children: [
                    Expanded(child: input(_first, hint: t.search.filters.min)),
                    Expanded(child: input(_last, hint: t.search.filters.max)),
                  ],
                )
              : input(_first),
        );
      },
    );
  }
}
