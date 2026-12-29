import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Preserves false separately from an unset boolean filter.
class BooleanFilterField extends StatefulWidget {
  /// Creates an independently rebuilt optional boolean editor.
  const BooleanFilterField({
    required this.field,
    required this.initialValue,
    required this.onChanged,
    super.key,
  });

  /// Source-owned label and declaration.
  final CatalogSearchField field;

  /// Initially selected boolean, if any.
  final CatalogBooleanValue? initialValue;

  /// Publishes only to the enclosing modal draft.
  final ValueChanged<CatalogSearchValue?> onChanged;

  @override
  State<BooleanFilterField> createState() => _BooleanFilterFieldState();
}

class _BooleanFilterFieldState extends State<BooleanFilterField> {
  late bool? _value = widget.initialValue?.value;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.s8,
      children: [
        SaText(
          widget.field.label.resolveLocale(t),
          style: AppTextStyle.bodyMedium.emphasized,
        ),
        SaOptionalBooleanSelector(
          value: _value,
          unsetLabel: t.search.filters.unset,
          falseLabel: t.common.no,
          trueLabel: t.common.yes,
          onChanged: (value) {
            setState(() => _value = value);
            widget.onChanged(value == null ? null : CatalogBooleanValue(value));
          },
        ),
      ],
    );
  }
}
