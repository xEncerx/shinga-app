import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// One labeled color choice with a contained circular response and selection ring.
class SaColorSwatch extends StatelessWidget {
  /// Creates a swatch; pass a null [onTap] to disable selection.
  const SaColorSwatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  /// Sample color, including any user-selected alpha.
  final Color color;

  /// Localized option description.
  final String label;

  /// Whether this option is current.
  final bool selected;

  /// Selects the sample.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sample = Color.alphaBlend(color, colors.surface);
    final luminance = sample.computeLuminance();
    // Black and white have equal WCAG contrast at luminance 0.179.
    final check = luminance > .179 ? Colors.black : Colors.white;
    final ring = (luminance - colors.surface.computeLuminance()).abs() < .1
        ? colors.onSurface
        : sample;
    return Semantics(
      label: label,
      enabled: onTap != null,
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkWell(
          customBorder: const _SwatchInkBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: AnimatedContainer(
                duration: AppMotion.feedback(context),
                curve: AppMotion.curve,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: selected ? 2 : 0,
                    color: selected ? ring : ring.withValues(alpha: 0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s4),
                  child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                    child: SizedBox.square(
                      dimension: 32,
                      child: selected
                          ? Center(
                              child: SaIcon(icon: AppIcons.check, color: check, size: 20),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep the 48 dp target; clip ink to the 40 dp inner edge of the selection ring.
class _SwatchInkBorder extends CircleBorder {
  const _SwatchInkBorder();

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      super.getOuterPath(rect.deflate(AppSpacing.s4), textDirection: textDirection);
}
