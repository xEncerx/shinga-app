import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Defines the color options for the [SaProgressIndicator].
sealed class SaProgressColor {
  const SaProgressColor();

  /// Creates a solid color option for the progress indicator.
  const factory SaProgressColor.solid(Color color, {Color? trackColor}) = _SolidProgressColor;

  /// Creates a gradient color option for the progress indicator.
  const factory SaProgressColor.gradient(Gradient gradient, {Color? trackColor}) =
      _GradientProgressColor;
}

final class _SolidProgressColor extends SaProgressColor {
  const _SolidProgressColor(this.color, {this.trackColor});

  final Color color;

  /// Optional track color for solid progress. If not provided, a default lighter version of the main color will be used.
  final Color? trackColor;
}

final class _GradientProgressColor extends SaProgressColor {
  const _GradientProgressColor(this.gradient, {this.trackColor});

  final Gradient gradient;

  /// Optional track color for gradient progress. If not provided, a default light color from the theme will be used.
  final Color? trackColor;
}

/// A customizable linear progress indicator widget.
class SaProgressIndicator extends StatelessWidget {
  /// Creates a [SaProgressIndicator] widget.
  const SaProgressIndicator({
    super.key,
    this.value,
    this.color,
    this.borderRadius,
    this.height = 4,
    this.shouldAnimateValue = false,
    this.animationDuration = const Duration(milliseconds: 300),
    this.animationCurve = Curves.easeInOut,
  });

  /// The current progress value between 0.0 and 1.0.
  ///
  /// If null, the indicator is indeterminate.
  final double? value;

  /// The color of the progress indicator.
  final SaProgressColor? color;

  /// The height of the progress indicator.
  final double height;

  /// The border radius of the progress indicator.
  final double? borderRadius;

  /// Whether to animate value changes smoothly.
  final bool shouldAnimateValue;

  /// The duration of the value change animation.
  final Duration animationDuration;

  /// The curve of the value change animation.
  final Curve animationCurve;

  @override
  Widget build(BuildContext context) {
    final target = value?.clamp(0.0, 1.0);
    if (target == null) return _ProgressTrack(indicator: this, value: null);
    final animate = shouldAnimateValue && !MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: target, end: target),
      duration: animate ? animationDuration : Duration.zero,
      curve: animationCurve,
      builder: (context, current, _) =>
          _ProgressTrack(indicator: this, value: animate ? current : target),
    );
  }
}

class _ProgressTrack extends StatelessWidget {
  const _ProgressTrack({required this.indicator, required this.value});
  final SaProgressIndicator indicator;
  final double? value;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final radius = BorderRadius.circular(indicator.borderRadius ?? AppRadius.r2);
    final paint = indicator.color ?? SaProgressColor.solid(scheme.primary);
    // Mask only the moving foreground; the track must not pick up the gradient.
    return switch (paint) {
      _SolidProgressColor(:final color, :final trackColor) => LinearProgressIndicator(
        value: value,
        color: color,
        minHeight: indicator.height,
        backgroundColor: trackColor ?? scheme.surfaceContainerHighest,
        borderRadius: radius,
      ),
      _GradientProgressColor(:final gradient, :final trackColor) => DecoratedBox(
        decoration: BoxDecoration(
          color: trackColor ?? scheme.surfaceContainerHighest,
          borderRadius: radius,
        ),
        child: ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: gradient.createShader,
          child: LinearProgressIndicator(
            value: value,
            color: Colors.white,
            backgroundColor: Colors.transparent,
            minHeight: indicator.height,
            borderRadius: radius,
          ),
        ),
      ),
    };
  }
}
