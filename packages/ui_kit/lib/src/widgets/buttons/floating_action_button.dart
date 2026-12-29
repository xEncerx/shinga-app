import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A floating action without implicit hero tags.
class SaFloatingActionButton extends StatelessWidget {
  /// Floating icon or other compact content.
  const SaFloatingActionButton({
    required this.child,
    required this.onPressed,
    this.tooltip,
    this.isLoading = false,
    this.backgroundColor,
    this.foregroundColor,
    this.size = 56,
    super.key,
  }) : _label = null;

  /// Floating action with a visible label.
  SaFloatingActionButton.extended({
    required SaIconSource icon,
    required Widget this._label,
    required this.onPressed,
    this.tooltip,
    this.isLoading = false,
    this.backgroundColor,
    this.foregroundColor,
    super.key,
  }) : child = SaIcon(icon: icon),
       size = 56;

  /// Action content.
  final Widget child;
  final Widget? _label;

  /// Activation callback.
  final VoidCallback? onPressed;

  /// Optional action description.
  final String? tooltip;

  /// Replaces the icon during work.
  final bool isLoading;

  /// Optional fill for contextual actions.
  final Color? backgroundColor;

  /// Matching foreground override.
  final Color? foregroundColor;

  /// Compact action extent.
  final double size;
  @override
  Widget build(BuildContext context) {
    final action = isLoading ? null : onPressed;
    final content = isLoading
        ? SaLoadingIndicator(size: 24, color: foregroundColor ?? context.colors.onPrimaryContainer)
        : child;
    if (_label case final label?) {
      return FloatingActionButton.extended(
        heroTag: null,
        tooltip: tooltip,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        onPressed: action,
        icon: content,
        label: label,
      );
    }

    return SizedBox.square(
      dimension: size,
      child: FloatingActionButton(
        heroTag: null,
        tooltip: tooltip,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        onPressed: action,
        child: content,
      ),
    );
  }
}
