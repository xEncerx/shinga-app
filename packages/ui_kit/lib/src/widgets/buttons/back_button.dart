import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A custom back button widget for the UI kit.
class SaBackButton extends StatelessWidget {
  /// Creates a [SaBackButton] instance.
  const SaBackButton({
    this.icon,
    this.onPressed,
    super.key,
  });

  /// The icon to display inside the back button.
  final SaIconSource? icon;

  /// The callback that is called when the button is tapped.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return UnconstrainedBox(
      child: SaIconButton.standard(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        style: const ButtonStyle(iconSize: WidgetStatePropertyAll(24)),
        icon:
            icon ??
            (Directionality.of(context) == TextDirection.ltr
                ? AppIcons.back
                : const SaIconSource.huge(HugeIconsStrokeRounded.arrowLeft01)),
        onPressed: onPressed ?? () => Navigator.of(context).pop(),
      ),
    );
  }
}
