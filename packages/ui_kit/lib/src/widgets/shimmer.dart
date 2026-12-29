import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';
import 'package:ui_kit/src/src.dart';

/// A widget that displays a shimmer effect.
class SaShimmer extends StatelessWidget {
  /// Creates a [SaShimmer] widget.
  const SaShimmer({
    super.key,
    this.baseColor,
    this.highlightColor,
    this.period = const Duration(seconds: 1),
    this.loop = 10,
    this.child,
  });

  /// The base color of the shimmer effect.
  ///
  /// Defaults to a neutral container tone.
  final Color? baseColor;

  /// The highlight color of the shimmer effect.
  ///
  /// Defaults to a contrasting neutral surface.
  final Color? highlightColor;

  /// The duration of the shimmer animation.
  final Duration period;

  /// The number of animation cycles before the placeholder becomes static.
  final int loop;

  /// The child widget to which the shimmer effect will be applied.
  ///
  /// Defaults to a [ColoredBox] with the effective base color if not provided.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final effectiveColor = baseColor ?? colors.surfaceContainerHigh;

    return Shimmer.fromColors(
      baseColor: effectiveColor,
      highlightColor: highlightColor ?? colors.surfaceContainerLowest,
      enabled: !MediaQuery.disableAnimationsOf(context),
      period: period,
      loop: loop,
      child:
          child ??
          SizedBox.expand(
            child: ColoredBox(color: effectiveColor),
          ),
    );
  }
}
