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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.s8,
    children: [
      SaText(
        widget.field.label.resolveLocale(Translations.of(context)),
        style: AppTextStyle.bodyMedium.emphasized,
      ),
      ChoiceFilterChips(
        options: widget.field.options,
        selected: {?_selected},
        onSelected: (id) {
          setState(() => _selected = _selected == id ? null : id);
          widget.onChanged(_selected == null ? null : CatalogSingleChoiceValue(_selected!));
        },
      ),
    ],
  );
}
