import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// An informational dialog with an optional dismiss button.
///
/// The application supplies [closeText] so the toolkit stays locale-independent.
class SaInfoDialog extends StatelessWidget {
  /// Creates a [SaInfoDialog] widget.
  const SaInfoDialog({
    super.key,
    this.icon,
    this.iconColor,
    this.title,
    this.titleTextStyle,
    this.description,
    this.descriptionTextStyle,
    this.closeText,
    this.backgroundColor,
    this.elevation,
    this.shape,
    this.insetPadding,
  });

  /// The icon displayed at the top of the dialog.
  final SaIconSource? icon;

  /// Color applied to the [icon].
  final Color? iconColor;

  /// The title text of the dialog.
  final String? title;

  /// Style for the title text.
  final TextStyle? titleTextStyle;

  /// The description text of the dialog.
  final String? description;

  /// Style for the description text.
  final TextStyle? descriptionTextStyle;

  /// The localized dismiss button label, or null to omit the button.
  final String? closeText;

  /// Background color of the dialog.
  final Color? backgroundColor;

  /// Elevation of the dialog.
  final double? elevation;

  /// Shape of the dialog border.
  final ShapeBorder? shape;

  /// Padding around the dialog when displayed.
  final EdgeInsets? insetPadding;

  @override
  Widget build(BuildContext context) {
    return SaAppDialog(
      icon: icon ?? const SaIconSource.huge(HugeIconsStrokeRounded.informationCircle),
      iconColor: iconColor ?? context.colors.primary,
      title: title != null ? SaText(title!) : null,
      titleTextStyle: titleTextStyle,
      content: description != null ? SaText(description!) : const SizedBox.shrink(),
      contentTextStyle: descriptionTextStyle,
      scrollable: true,
      actions: closeText != null
          ? [
              SaPrimaryButton(
                onPressed: () => Navigator.of(context).pop(),
                child: SaText(closeText!),
              ),
            ]
          : null,
      backgroundColor: backgroundColor,
      elevation: elevation,
      shape: shape,
      insetPadding: insetPadding,
    );
  }
}

/// Shows an informational dialog without requiring a dismiss button.
///
/// Pass a localized [closeText] to add a button that only closes the dialog.
Future<void> showInfoDialog(
  BuildContext context,
  String title,
  String description, {
  String? closeText,
}) => showDialog<void>(
  context: context,
  builder: (_) => SaInfoDialog(
    title: title,
    description: description,
    closeText: closeText,
  ),
);
