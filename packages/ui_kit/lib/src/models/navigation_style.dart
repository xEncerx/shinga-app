import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Visual configuration shared by [SaNavigationBar] and [SaNavigationRail].
///
/// Null colors fall back to the active [ColorScheme]. Geometry defaults are
/// shared by both variants so switching between horizontal and vertical
/// navigation keeps the same rhythm.
@immutable
class SaNavigationStyle {
  /// Creates a navigation island style.
  const SaNavigationStyle({
    this.backgroundColor,
    this.selectedColor,
    this.foregroundColor,
    this.selectedForegroundColor,
    this.outlineColor,
    this.scrimColor,
    this.scrimOpacity,
    this.padding = const EdgeInsets.all(AppSpacing.s8),
    this.margin = const EdgeInsets.all(AppSpacing.s12),
    this.itemExtent = 48,
    this.iconSize = 24,
    this.labelStyle,
    this.animationDuration = const Duration(milliseconds: 260),
    this.animationCurve = Curves.easeOutCubic,
    this.elevation = 8,
    this.scrimHeight = 70,
  });

  /// Fill color of the island.
  final Color? backgroundColor;

  /// Fill color of the selected destination pill.
  final Color? selectedColor;

  /// Icon color of unselected destinations.
  final Color? foregroundColor;

  /// Icon and label color of the selected destination.
  final Color? selectedForegroundColor;

  /// Subtle border color around the island.
  final Color? outlineColor;

  /// Bottom scrim color used by [SaNavigationBar].
  final Color? scrimColor;

  /// Bottom scrim opacity. Defaults to a brightness-aware value.
  final double? scrimOpacity;

  /// Inner padding between the island edge and its destinations.
  final EdgeInsetsGeometry padding;

  /// Outer margin around the island.
  final EdgeInsetsGeometry margin;

  /// Square size of an unselected destination.
  final double itemExtent;

  /// Icon size inside each destination.
  final double iconSize;

  /// Text style of the selected label.
  final TextStyle? labelStyle;

  /// Duration of selection and label transitions.
  final Duration animationDuration;

  /// Curve of selection and label transitions.
  final Curve animationCurve;

  /// Elevation of the floating island.
  final double elevation;

  /// Height of the bottom scrim painted above the screen bottom.
  final double scrimHeight;
}
