import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/forms/controlled_form_field.dart';
import 'package:ui_kit/ui_kit.dart';

/// A form-integrated PIN / OTP field that wraps [SaPinField] with [FormField].
class SaFormPinField extends StatelessWidget {
  /// Creates a [SaFormPinField] widget.
  const SaFormPinField({
    super.key,

    // Form params
    this.initialValue,
    this.validator,
    this.autovalidateMode = AutovalidateMode.disabled,
    this.onSaved,
    this.enabled = true,

    // Reuse SaPinField params
    this.controller,
    this.focusNode,
    this.width = 42,
    this.height = 48,
    this.focusedSizeFactor = 1.1,
    this.defaultPinTheme,
    this.focusedPinTheme,
    this.submittedPinTheme,
    this.errorPinTheme,
    this.disabledPinTheme,
    this.textStyle,
    this.length = 6,
    this.spacing,
    this.onCompleted,
    this.onChanged,
    this.onSubmitted,
    this.inputFormatters = const [],
    this.keyboardType = TextInputType.number,
    this.cursorBuilder,
  });

  /// The initial value of the PIN field.
  final String? initialValue;

  /// An optional method that validates an input. Returns an error string to
  /// display if the input is invalid, or null otherwise.
  final FormFieldValidator<String>? validator;

  /// Used to configure the auto validation of [FormField].
  final AutovalidateMode autovalidateMode;

  /// Called when the field is saved via the form.
  final FormFieldSetter<String>? onSaved;

  /// Whether the field is enabled.
  final bool enabled;

  /// Optional controller to read or manipulate the current PIN value.
  ///
  /// If `null`, an internal controller is created and managed automatically.
  final TextEditingController? controller;

  /// Optional focus node to control keyboard focus programmatically.
  final FocusNode? focusNode;

  /// Width of a single cell in logical pixels. Defaults to `42`.
  final double width;

  /// Height of a single cell in logical pixels. Defaults to `48`.
  final double height;

  /// Uniform scale factor applied to the cell size when it is focused.
  final double focusedSizeFactor;

  /// Visual overrides for the **default** (unfocused, empty) cell state.
  final SaPinCellThemeData? defaultPinTheme;

  /// Visual overrides for the **focused** (active cursor) cell state.
  final SaPinCellThemeData? focusedPinTheme;

  /// Visual overrides for the **submitted** (digit entered) cell state.
  final SaPinCellThemeData? submittedPinTheme;

  /// Visual overrides for the **error** cell state.
  final SaPinCellThemeData? errorPinTheme;

  /// Visual overrides for the **disabled** (non-interactive) cell state.
  final SaPinCellThemeData? disabledPinTheme;

  /// Text style applied to the digit inside each cell.
  final TextStyle? textStyle;

  /// Number of individual PIN cells (digits). Defaults to `6`.
  final int length;

  /// Horizontal gap between adjacent cells in logical pixels.
  final double? spacing;

  /// Called once when the user has entered all [length] digits.
  final ValueChanged<String>? onCompleted;

  /// Called whenever the PIN value changes, including intermediate states.
  final ValueChanged<String>? onChanged;

  /// Called when the user submits the field from the keyboard.
  final ValueChanged<String>? onSubmitted;

  /// Additional input formatters applied to the underlying text field.
  final List<TextInputFormatter> inputFormatters;

  /// Keyboard type shown when the field gains focus. Defaults to
  /// [TextInputType.number].
  final TextInputType keyboardType;

  /// Custom widget rendered as the blinking cursor inside the focused cell.
  final Widget? cursorBuilder;

  @override
  Widget build(BuildContext context) => $ControlledFormField(
    controller: controller,
    initialValue: initialValue,
    validator: validator,
    onSaved: onSaved,
    autovalidateMode: autovalidateMode,
    enabled: enabled,
    builder: (field, activeController) => Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.s4,
      children: [
        SaPinField(
          controller: activeController,
          focusNode: focusNode,
          width: width,
          height: height,
          showError: field.hasError,
          enabled: enabled,
          focusedSizeFactor: focusedSizeFactor,
          defaultPinTheme: defaultPinTheme,
          focusedPinTheme: focusedPinTheme,
          submittedPinTheme: submittedPinTheme,
          errorPinTheme: errorPinTheme,
          disabledPinTheme: disabledPinTheme,
          textStyle: textStyle,
          length: length,
          spacing: spacing,
          inputFormatters: inputFormatters,
          keyboardType: keyboardType,
          cursorBuilder: cursorBuilder,
          onChanged: onChanged,
          onCompleted: (v) {
            field.save();
            onCompleted?.call(v);
          },
          onSubmitted: (v) {
            field.save();
            onSubmitted?.call(v);
          },
        ),
        if (field.errorText case final error?)
          Semantics(
            liveRegion: true,
            child: SaText(
              error,
              style: AppTextStyle.bodySmall.copyWith(color: context.colors.error),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    ),
  );
}
