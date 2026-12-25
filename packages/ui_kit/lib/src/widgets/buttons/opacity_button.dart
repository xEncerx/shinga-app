import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/buttons/button_base.dart';
import 'package:ui_kit/ui_kit.dart';

/// A tonal button with a translucent background.
class SaOpacityButton extends StatelessWidget {
  /// Creates a [SaOpacityButton] widget.
  const SaOpacityButton({
    required this.child,
    super.key,
    this.onPressed,
    this.onLongPress,
    this.width,
    this.height = 36,
    this.primaryColor,
    this.backgroundColor,
    this.foregroundColor,
    this.borderRadius,
    this.padding,
    this.border = BorderSide.none,
    this.elevation = 0,
  });

  /// Creates a [SaOpacityButton] with an icon and label.
  ///
  /// The [icon] and [label] are arranged in a row with spacing between them.
  /// If [icon] is null, this constructor creates a button without an icon.
  SaOpacityButton.icon({
    required Widget label,
    super.key,
    Widget? icon,
    SaIconAlignment iconAlignment = SaIconAlignment.start,
    this.onPressed,
    this.onLongPress,
    this.width,
    this.height = 36,
    this.primaryColor,
    this.backgroundColor,
    this.foregroundColor,
    this.borderRadius,
    this.padding,
    this.border = BorderSide.none,
    this.elevation = 0,
  }) : child = icon != null
           ? SaIconText(
               icon: icon,
               label: label,
               iconAlignment: iconAlignment,
             )
           : label;

  /// The fixed width of the button.
  ///
  /// When null the button sizes itself to its content along the main axis.
  final double? width;

  /// The fixed height of the button.
  final double height;

  /// The callback when button is pressed.
  final VoidCallback? onPressed;

  /// The callback when button is long-pressed.
  final VoidCallback? onLongPress;

  /// The elevation of the button, producing a drop shadow.
  ///
  /// Defaults to `0` (no shadow).
  final double elevation;

  /// The primary color used for the button. Defaults to theme's primary color.
  final Color? primaryColor;

  /// The background color of the button.
  ///
  /// Defaults to primary color with 0.15 opacity.
  final Color? backgroundColor;

  /// The foreground color (text/icon color) of the button.
  final Color? foregroundColor;

  /// The corner radius of the button. Defaults to a full pill
  /// (`AppRadius.button`).
  final BorderRadius? borderRadius;

  /// An optional border drawn around the button's perimeter.
  final BorderSide border;

  /// The internal padding of the button.
  ///
  /// Defaults to horizontal `AppSpacing.l` and vertical `AppSpacing.s`.
  final EdgeInsetsGeometry? padding;

  /// The widget to display inside the button.
  final Widget child;

  bool get _isEnabled => onPressed != null || onLongPress != null;

  BorderRadius get _effectiveBorderRadius =>
      borderRadius ?? BorderRadius.circular(AppRadius.button);

  EdgeInsetsGeometry get _effectivePadding =>
      padding ??
      const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.s,
      );

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colors;
    final pc = primaryColor ?? colorScheme.primary;

    final buttonStyle = _resolveStyle(colorScheme, pc);

    return SaButtonBase(
      shape: RoundedRectangleBorder(
        borderRadius: _effectiveBorderRadius,
        side: border,
      ),
      backgroundColor: buttonStyle.bg,
      foregroundColor: buttonStyle.fg,
      enabled: _isEnabled,
      onPressed: onPressed,
      onLongPress: onLongPress,
      elevation: _isEnabled ? elevation : 0,
      shadowColor: colorScheme.shadow,
      topHighlightColor: colorScheme.surface.withValues(alpha: 0.45),
      iconTheme: const IconThemeData(size: 20),
      width: width,
      height: height,
      child: Padding(
        padding: _effectivePadding,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[child],
        ),
      ),
    );
  }

  ({Color bg, Color fg}) _resolveStyle(
    ColorScheme colors,
    Color pc,
  ) {
    if (!_isEnabled) {
      return (
        bg: colors.onSurface.withValues(alpha: 0.12),
        fg: colors.onSurface.withValues(alpha: 0.38),
      );
    }

    return (
      bg: backgroundColor?.withValues(alpha: 0.15) ?? pc.withValues(alpha: 0.15),
      fg: foregroundColor ?? backgroundColor ?? pc,
    );
  }
}
