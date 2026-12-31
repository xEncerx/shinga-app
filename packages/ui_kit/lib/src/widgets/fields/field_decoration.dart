import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Publishes the enclosing kit surface, including live card and dialog color changes.
class $FieldSurface extends InheritedWidget {
  /// Shares the actual background with nested inputs.
  const $FieldSurface({required this.color, required super.child, super.key});

  /// Background painted by the enclosing surface.
  final Color color;

  @override
  bool updateShouldNotify($FieldSurface oldWidget) => oldWidget.color != color;
}

/// Keeps the caption outside the fill and names the actual input for accessibility.
class $LabeledField extends StatelessWidget {
  /// Associates [label] with [child] when a caption is provided.
  const $LabeledField({required this.label, required this.child, super.key});

  /// Visible and spoken caption.
  final String? label;

  /// Decorated control.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.s4,
      children: [
        if (text != null && text.isNotEmpty)
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.s12),
              child: SaText(text, style: AppTextStyle.labelLarge),
            ),
          ),
        Flexible(
          child: Semantics(label: text, child: child),
        ),
      ],
    );
  }
}

/// Single source of input geometry for text, form and selection controls.
InputDecoration $fieldDecoration(
  BuildContext context, {
  required bool enabled,
  bool readOnly = false,
  bool multiline = false,
  String? hint,
  String? error,
  int? errorMaxLines,
  Widget? prefix,
  Widget? suffix,
}) {
  final colors = context.colors;
  final surface = context.dependOnInheritedWidgetOfExactType<$FieldSurface>()?.color;
  final raised =
      surface == colors.surfaceContainerHigh || surface == colors.surfaceContainerHighest;
  final fill = switch ((enabled, readOnly)) {
    (false, _) =>
      surface == colors.surfaceContainerLow
          ? colors.surfaceContainerHighest
          : colors.surfaceContainerLow,
    (true, true) =>
      raised || surface == colors.surfaceContainerLow
          ? colors.surfaceContainer
          : colors.surfaceContainerHighest,
    (true, false) => raised ? colors.surface : colors.surfaceContainerHigh,
  };
  final shape = OutlineInputBorder(
    borderRadius: BorderRadius.circular(multiline ? AppRadius.r20 : AppRadius.full),
    borderSide: BorderSide.none,
  );
  final invalid = shape.copyWith(borderSide: BorderSide(color: colors.error, width: 2));
  return InputDecoration(
    enabled: enabled,
    hintText: hint,
    errorText: error,
    errorMaxLines: errorMaxLines ?? 5,
    filled: true,
    fillColor: fill,
    hoverColor: colors.onSurface.withValues(alpha: 0.08),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.s16,
      vertical: AppSpacing.s12,
    ),
    constraints: const BoxConstraints(minHeight: 48),
    border: shape,
    enabledBorder: shape,
    disabledBorder: shape,
    focusedBorder: shape.copyWith(borderSide: BorderSide(color: colors.primary, width: 2)),
    errorBorder: invalid,
    focusedErrorBorder: invalid.copyWith(borderSide: BorderSide(color: colors.error, width: 3)),
    prefixIcon: prefix == null
        ? null
        : SizedBox.square(dimension: 48, child: Center(child: prefix)),
    suffixIcon: suffix,
    prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    suffixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
  );
}
