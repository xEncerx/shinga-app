import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/src.dart';

/// An enumeration of different state message types used in [SaStateMessage].
enum SaStateMessageType {
  /// Informational state message, typically used for neutral messages.
  info,

  /// Error state message, typically used for error or failure messages.
  error,

  /// Success state message, typically used for success or completion messages.
  success,

  /// Warning state message, typically used for cautionary messages.
  warning,

  /// Empty state message, typically used for empty or no data messages.
  empty,
}

/// A widget that displays a state message.
class SaStateMessage extends StatelessWidget {
  /// Creates a [SaStateMessage] widget.
  const SaStateMessage({
    required this.title,
    this.description,
    this.icon,
    this.spacing,
    this.buttonText,
    this.onPressed,
    this.stateType = SaStateMessageType.empty,
    this.compact = false,
    super.key,
  });

  /// Creates an empty state message.
  const SaStateMessage.empty({
    required this.title,
    this.description,
    this.spacing,
    this.compact = false,
    super.key,
  }) : stateType = SaStateMessageType.empty,
       icon = null,
       buttonText = null,
       onPressed = null;

  /// Creates a warning state message.
  const SaStateMessage.warning({
    required this.title,
    this.description,
    this.spacing,
    this.buttonText,
    this.onPressed,
    super.key,
    this.compact = false,
  }) : stateType = SaStateMessageType.warning,
       icon = AppIcons.warning;

  /// Creates an error state message.
  const SaStateMessage.error({
    required this.title,
    this.description,
    this.spacing,
    this.buttonText,
    this.onPressed,
    super.key,
    this.compact = false,
  }) : stateType = SaStateMessageType.error,
       icon = AppIcons.error;

  /// Creates a success state message.
  const SaStateMessage.success({
    required this.title,
    this.description,
    this.spacing,
    super.key,
    this.compact = false,
  }) : stateType = SaStateMessageType.success,
       icon = AppIcons.success,
       buttonText = null,
       onPressed = null;

  /// Creates an info state message.
  const SaStateMessage.info({
    required this.title,
    this.description,
    this.spacing,
    super.key,
    this.compact = false,
  }) : stateType = SaStateMessageType.info,
       icon = AppIcons.info,
       buttonText = null,
       onPressed = null;

  /// The title text of the state message.
  final String title;

  /// The optional description text.
  final String? description;

  /// The optional icon to display.
  final SaIconSource? icon;

  /// The spacing between elements.
  final double? spacing;

  /// The optional button text.
  final String? buttonText;

  /// The optional button press callback.
  final VoidCallback? onPressed;

  /// The type of state message.
  final SaStateMessageType stateType;

  /// Uses a content-sized inline layout instead of a centered page state.
  final bool compact;

  /// Builds the widget tree for this state message.
  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colors;
    final (fg, bg) = _getColors(context);

    final content = Column(
      spacing: spacing ?? AppSpacing.s8,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon case final glyph?)
          if (compact)
            SaIcon(icon: glyph, color: colorScheme.onSurfaceVariant)
          else
            SaMotif(
              size: 96,
              color: bg,
              child: SaIcon(icon: glyph, color: fg),
            ),
        SaText(
          title,
          textAlign: compact ? TextAlign.start : TextAlign.center,
          style: compact ? AppTextStyle.bodyMedium.emphasized : AppTextStyle.headlineSmall,
        ),
        if (description != null)
          SaText(
            description!,
            textAlign: compact ? TextAlign.start : TextAlign.center,
            style: (compact ? AppTextStyle.bodyMedium : AppTextStyle.titleSmall).copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        if (buttonText != null) SaButton.tonal(onPressed: onPressed, label: SaText(buttonText!)),
      ],
    );
    if (compact) return content;
    return Center(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child: content),
    );
  }

  (Color fg, Color bg) _getColors(BuildContext context) {
    final colorScheme = context.colors;
    final appColors = context.appColors;

    switch (stateType) {
      case SaStateMessageType.info:
        return (colorScheme.onPrimary, colorScheme.primary);
      case SaStateMessageType.error:
        return (colorScheme.onErrorContainer, colorScheme.errorContainer);
      case SaStateMessageType.success:
        return (appColors.onSuccessContainer, appColors.successContainer);
      case SaStateMessageType.warning:
        return (appColors.onWarningContainer, appColors.warningContainer);
      case SaStateMessageType.empty:
        return (colorScheme.onSurfaceVariant, colorScheme.surfaceContainerHighest);
    }
  }
}
