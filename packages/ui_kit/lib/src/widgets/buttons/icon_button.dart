import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/buttons/button_base.dart';
import 'package:ui_kit/ui_kit.dart';

/// A styled icon button built on the shared ui_kit button surface.
///
/// It keeps the default 48×48 layout of a Material [IconButton] while sharing
/// the hover spotlight and interaction feedback of the other buttons.
class SaIconButton extends StatelessWidget {
  /// Creates a [SaIconButton] widget.
  const SaIconButton({
    required this.icon,
    super.key,
    this.onPressed,
    this.onLongPress,
    this.visualDensity,
    this.padding,
    this.alignment,
    this.splashRadius,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
    this.enableFeedback,
    this.constraints,
    this.style,
    this.isSelected,
  });

  /// The icon to display inside the button.
  final SaIcon icon;

  /// The callback when button is pressed.
  final VoidCallback? onPressed;

  /// The callback when button is long-pressed.
  final VoidCallback? onLongPress;

  /// Defines how compact the button's layout will be.
  ///
  /// See [VisualDensity] for more details.
  final VisualDensity? visualDensity;

  /// The padding around the button's icon.
  final EdgeInsetsGeometry? padding;

  /// Defines how the icon is positioned within the button.
  ///
  /// Defaults to [Alignment.center].
  final AlignmentGeometry? alignment;

  /// The splash radius of the button's [InkWell].
  ///
  /// If null, the default splash radius is used.
  final double? splashRadius;

  /// An optional focus node to control focus behavior.
  final FocusNode? focusNode;

  /// Whether the button should be focused automatically.
  ///
  /// Defaults to `false`.
  final bool autofocus;

  /// The text displayed when the user hovers over or long-presses the button.
  final String? tooltip;

  /// Whether detected gestures should provide acoustic and/or haptic feedback.
  ///
  /// Defaults to the value from the parent [IconTheme].
  final bool? enableFeedback;

  /// Optional size constraints for the button.
  ///
  /// When not null, overrides the default minimum and maximum size constraints.
  final BoxConstraints? constraints;

  /// Customizes the button's appearance using [ButtonStyle].
  final ButtonStyle? style;

  /// Whether the button is in a selected state.
  ///
  /// Used together with [ButtonStyle.iconColor] and [ButtonStyle.foregroundColor]
  /// to apply different colors when selected.
  final bool? isSelected;

  bool get _isEnabled => onPressed != null || onLongPress != null;

  Color _resolveDefaultForeground(BuildContext context) {
    final colors = context.colors;
    if (!_isEnabled) {
      return colors.onSurface.withValues(alpha: 0.38);
    }
    if (isSelected ?? false) {
      return colors.primary;
    }
    return colors.onSurfaceVariant;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final states = <WidgetState>{
      if (!_isEnabled) WidgetState.disabled,
      if (isSelected ?? false) WidgetState.selected,
    };
    final buttonStyle = style;
    final background = buttonStyle?.backgroundColor?.resolve(states) ?? Colors.transparent;
    final foreground =
        buttonStyle?.foregroundColor?.resolve(states) ?? _resolveDefaultForeground(context);
    final shape =
        buttonStyle?.shape?.resolve(states) ??
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
          side: buttonStyle?.side?.resolve(states) ?? BorderSide.none,
        );
    final elevation = buttonStyle?.elevation?.resolve(states) ?? 0;
    final resolvedPadding = padding ?? buttonStyle?.padding?.resolve(states) ?? EdgeInsets.zero;
    final adjustment = visualDensity?.baseSizeAdjustment ?? Offset.zero;
    final effectiveConstraints =
        constraints ??
        BoxConstraints(
          minWidth: 48 + adjustment.dx,
          minHeight: 48 + adjustment.dy,
        );

    return SaButtonBase(
      shape: shape,
      backgroundColor: background,
      foregroundColor: foreground,
      enabled: _isEnabled,
      onPressed: onPressed,
      onLongPress: onLongPress,
      elevation: elevation,
      shadowColor: colors.shadow,
      focusNode: focusNode,
      autofocus: autofocus,
      splashRadius: splashRadius,
      enableFeedback: enableFeedback ?? true,
      tooltip: tooltip,
      isSelected: isSelected,
      constraints: effectiveConstraints,
      child: Align(
        alignment: alignment ?? Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: Padding(
          padding: resolvedPadding,
          child: icon,
        ),
      ),
    );
  }
}
