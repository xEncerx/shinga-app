import 'package:material_ui/material_ui.dart';

/// Shared controller ownership and reset baseline for text and PIN forms.
class $ControlledFormField extends StatefulWidget {
  /// Tracks the supplied controller without taking ownership of it.
  const $ControlledFormField({
    required this.controller,
    required this.initialValue,
    required this.enabled,
    required this.validator,
    required this.onSaved,
    required this.autovalidateMode,
    required this.builder,
    super.key,
  });

  /// Borrowed controller or null to own a draft.
  final TextEditingController? controller;

  /// Explicit reset value, otherwise captured on attachment.
  final String? initialValue;

  /// Whether this form field participates in editing.
  final bool enabled;

  /// Validation for the current text.
  final FormFieldValidator<String>? validator;

  /// Called by Form.save.
  final FormFieldSetter<String>? onSaved;

  /// Validation timing.
  final AutovalidateMode autovalidateMode;

  /// Builds the actual editor without a second source of truth.
  final Widget Function(FormFieldState<String>, TextEditingController) builder;

  @override
  State<$ControlledFormField> createState() => _ControlledFormFieldState();
}

class _ControlledFormFieldState extends State<$ControlledFormField> {
  late TextEditingController _controller;
  late bool _ownsController;
  late String _baseline;
  final _fieldKey = GlobalKey<FormFieldState<String>>();
  bool _resetting = false;

  @override
  void initState() {
    super.initState();
    _attach(widget.controller);
  }

  void _attach(TextEditingController? controller, [TextEditingValue? draft]) {
    _ownsController = controller == null;
    _controller =
        controller ??
        (draft == null
            ? TextEditingController(text: widget.initialValue ?? '')
            : TextEditingController.fromValue(draft));
    _baseline = widget.initialValue ?? _controller.text;
    _controller.addListener(_sync);
  }

  void _sync() {
    final field = _fieldKey.currentState;
    if (!_resetting && field != null && field.value != _controller.text) {
      field.didChange(_controller.text);
    }
  }

  @override
  void didUpdateWidget($ControlledFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final draft = _controller.value;
      _controller.removeListener(_sync);
      if (_ownsController) _controller.dispose();
      _attach(widget.controller, draft);
    } else if (oldWidget.initialValue != widget.initialValue) {
      _baseline = widget.initialValue ?? _baseline;
    }
  }

  void _reset() {
    _resetting = true;
    if (_controller.text != _baseline) _controller.text = _baseline;
    _resetting = false;
  }

  @override
  void dispose() {
    _controller.removeListener(_sync);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SaTextFormField(
      initialText: _controller.text,
      key: _fieldKey,
      enabled: widget.enabled,
      initialValue: _baseline,
      onReset: _reset,
      validator: widget.validator,
      autovalidateMode: widget.autovalidateMode,
      onSaved: widget.onSaved,
      builder: (field) => widget.builder(field, _controller),
    );
  }
}

class _SaTextFormField extends FormField<String> {
  const _SaTextFormField({
    required this.initialText,
    required super.builder,
    super.key,
    super.enabled,
    super.initialValue,
    super.onReset,
    super.validator,
    super.autovalidateMode,
    super.onSaved,
  });

  final String initialText;

  @override
  FormFieldState<String> createState() => _SaTextFormFieldState();
}

class _SaTextFormFieldState extends FormFieldState<String> {
  @override
  void initState() {
    super.initState();
    setValue((widget as _SaTextFormField).initialText);
  }

  @override
  void didUpdateWidget(covariant _SaTextFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    setValue((widget as _SaTextFormField).initialText);
  }
}
