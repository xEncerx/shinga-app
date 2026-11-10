import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/filters/fields/optional_filter_field.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Owns text editing and enablement independently of other filter fields.
class TextFilterField extends StatefulWidget {
  /// Creates a text draft committed only when the enclosing form is saved.
  const TextFilterField({
    required this.field,
    required this.initialValue,
    required this.onSaved,
    super.key,
  });

  /// Source declaration used for its label.
  final CatalogSearchField field;

  /// Initial active value, distinct from an unset field.
  final CatalogTextValue? initialValue;

  /// Receives the active value or null on form publication.
  final ValueChanged<CatalogSearchValue?> onSaved;

  @override
  State<TextFilterField> createState() => _TextFilterFieldState();
}

class _TextFilterFieldState extends State<TextFilterField> {
  late final _controller = TextEditingController(text: widget.initialValue?.value ?? '');
  late bool _enabled = widget.initialValue != null;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormField<void>(
    onSaved: (_) => widget.onSaved(_enabled ? CatalogTextValue(_controller.text) : null),
    builder: (_) => OptionalFilterField(
      label: widget.field.label.resolveLocale(Translations.of(context)),
      enabled: _enabled,
      onChanged: (enabled) => setState(() => _enabled = enabled),
      child: SaTextField(controller: _controller),
    ),
  );
}
