import 'dart:async';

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

  /// Localized success announcement for assistive technology.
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
  bool _writing = false;
  Timer? _reset;
  bool get _copied => _reset != null;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final resolve = widget.getTextToCopy;
    if (_writing || resolve == null) return;
    _writing = true;
    try {
      final success = await SaClipboard.copy(
        context: context,
        getTextToCopy: resolve,
        copyFailedMessage: widget.copyFailedMessage,
      );
      if (!mounted) return;
      _reset?.cancel();
      setState(() {
        _reset = success
            ? Timer(const Duration(milliseconds: 1500), () {
                setState(() => _reset = null);
              })
            : null;
      });
    } finally {
      _writing = false;
    }
  }

  Widget _feedback(BuildContext context, Widget original) {
    return Semantics(
      liveRegion: true,
      label: _copied ? widget.copiedMessage : null,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _copied ? 1 : 0),
        duration: AppMotion.feedback(context),
        curve: AppMotion.curve,
        child: original,
        builder: (context, progress, child) => Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: 1 - progress,
              alwaysIncludeSemantics: true,
              child: child,
            ),
            if (progress > 0)
              Positioned.fill(
                child: Opacity(
                  opacity: progress,
                  child: Transform.scale(
                    scale: .8 + .2 * progress,
                    child: const Center(child: SaIcon(icon: AppIcons.check)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.getTextToCopy == null ? null : _copy;
    return SaButton.text(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: widget.foregroundColor,
        padding: widget.padding,
        shape: widget.borderRadius == null
            ? null
            : RoundedRectangleBorder(borderRadius: widget.borderRadius!),
      ),
      label: widget.icon == null
          ? _feedback(context, widget.child)
          : SaIconText(
              icon: _feedback(context, widget.icon!),
              label: widget.child,
              iconAlignment: widget.iconAlignment,
            ),
    );
  }
}
