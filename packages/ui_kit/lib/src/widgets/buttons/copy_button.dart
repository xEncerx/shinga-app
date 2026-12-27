import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A secondary action that copies a lazily resolved value, not its label.
class SaCopyButton extends StatefulWidget {
  /// Presents a plain text button.
  const SaCopyButton({
    required this.child,
    required this.getTextToCopy,
    required this.copiedMessage,
    required this.copyFailedMessage,
    super.key,
    this.foregroundColor,
    this.borderRadius,
    this.padding,
  }) : icon = null,
       iconAlignment = SaIconAlignment.start;

  /// Presents a label with the standard copy icon or a supplied alternative.
  const SaCopyButton.icon({
    required Widget label,
    required this.getTextToCopy,
    required this.copiedMessage,
    required this.copyFailedMessage,
    super.key,
    Widget? icon,
    this.iconAlignment = SaIconAlignment.start,
    this.foregroundColor,
    this.borderRadius,
    this.padding,
  }) : child = label,
       icon = icon ?? const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.copy01));

  /// The visible label, independent of copied data.
  final Widget child;

  /// The leading or trailing visual for the icon variant.
  final Widget? icon;

  /// Placement relative to the label.
  final SaIconAlignment iconAlignment;

  /// Supplies the current payload on activation; null disables the action.
  final ValueGetter<String>? getTextToCopy;

  /// Localized acknowledgement for desktop platforms.
  final String copiedMessage;

  /// Localized feedback for an unsuccessful copy.
  final String copyFailedMessage;

  /// Overrides the enabled label and icon color.
  final Color? foregroundColor;

  /// Overrides the text button's corner radius.
  final BorderRadius? borderRadius;

  /// Overrides the text button's content padding.
  final EdgeInsetsGeometry? padding;

  @override
  State<SaCopyButton> createState() => _SaCopyButtonState();
}

class _SaCopyButtonState extends State<SaCopyButton> {
  bool _busy = false;

  Future<void> _copy() async {
    final resolve = widget.getTextToCopy;
    if (_busy || resolve == null) return;
    setState(() => _busy = true);
    try {
      await SaClipboard.copy(
        context: context,
        getTextToCopy: resolve,
        copiedMessage: widget.copiedMessage,
        copyFailedMessage: widget.copyFailedMessage,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || widget.getTextToCopy == null ? null : _copy;
    if (widget.icon case final icon?) {
      return SaTextButton.icon(
        label: widget.child,
        icon: icon,
        iconAlignment: widget.iconAlignment,
        foregroundColor: widget.foregroundColor,
        borderRadius: widget.borderRadius,
        padding: widget.padding,
        onPressed: onPressed,
      );
    }
    return SaTextButton(
      foregroundColor: widget.foregroundColor,
      borderRadius: widget.borderRadius,
      padding: widget.padding,
      onPressed: onPressed,
      child: widget.child,
    );
  }
}
