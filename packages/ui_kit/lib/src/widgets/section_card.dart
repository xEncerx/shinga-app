import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/fields/field_decoration.dart';
import 'package:ui_kit/ui_kit.dart';

/// A neutral surface without implicit outer margins.
class SaCard extends StatelessWidget {
  /// Wraps independent content.
  const SaCard({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.s16),
    this.color,
    super.key,
  });

  /// Surface content.
  final Widget child;

  /// Insets owned by this card.
  final EdgeInsetsGeometry padding;

  /// Optional semantic surface color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final background = color ?? context.colors.surfaceContainerLow;
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(AppRadius.r20),
      child: $FieldSurface(
        color: background,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A logical section independent of background or elevation.
class SaSection extends StatelessWidget {
  /// No space is reserved for an absent heading.
  const SaSection({required this.child, this.title, this.icon, this.action, super.key});

  /// Section contents.
  final Widget child;

  /// Optional heading.
  final Widget? title;

  /// Optional heading glyph.
  final Widget? icon;

  /// Optional contextual action.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    if (title == null && icon == null && action == null) return child;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.s8,
      children: [
        Row(
          spacing: AppSpacing.s8,
          children: [
            ?icon,
            Expanded(
              child: Semantics(
                header: true,
                child: DefaultTextStyle(
                  style: AppTextStyle.titleSmall.copyWith(color: context.colors.primary),
                  child: title ?? const SizedBox.shrink(),
                ),
              ),
            ),
            ?action,
          ],
        ),
        child,
      ],
    );
  }
}

/// A prominent choice among alternative ways to complete a task.
class SaActionCard extends StatelessWidget {
  /// Icon and label share a single interaction target.
  const SaActionCard({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    super.key,
  });

  /// Action glyph.
  final SaIconSource icon;

  /// Wrapping action description.
  final Widget label;

  /// Runs the action when available.
  final VoidCallback? onPressed;

  /// Replace only the glyph during work.
  final bool isLoading;

  @override
  Widget build(BuildContext context) => FilledButton.tonal(
    onPressed: isLoading ? null : onPressed,
    style: FilledButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.r24)),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s20),
      textStyle: AppTextStyle.labelLarge,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.s12,
      children: [
        if (isLoading) const SaLoadingIndicator(size: 32) else SaIcon(icon: icon, size: 32),
        DefaultTextStyle.merge(textAlign: TextAlign.center, child: label),
      ],
    ),
  );
}

/// Decorative Material shape behind a focal graphic.
class SaMotif extends StatelessWidget {
  /// Defaults to a softly scalloped expressive surface.
  const SaMotif({required this.child, this.shape, this.color, this.size = 120, super.key});

  /// Focal content.
  final Widget child;

  /// Optional semantic fill.
  final Color? color;

  /// Optional alternate outline.
  final ShapeBorder? shape;

  /// Square extent of the motif.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Material(
      shape: shape ?? MaterialShapeBorder(shape: MaterialShapes.cookie9Sided),
      color: color ?? context.colors.secondaryContainer,
      child: Center(
        child: IconTheme.merge(
          data: IconThemeData(size: size * .46, color: context.colors.onSecondaryContainer),
          child: child,
        ),
      ),
    ),
  );
}
