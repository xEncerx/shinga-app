import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Immediately edits a nullable personal score in a compact rating control.
class TitleDetailRatingSlider extends StatelessWidget {
  /// Uses zero only as the visual reset position.
  const TitleDetailRatingSlider({this.rating, this.onRatingChanged, super.key});

  /// Nullable personal score from one through ten.
  final int? rating;

  /// Receives null for reset and a score otherwise.
  final ValueChanged<int?>? onRatingChanged;

  void _change(double value) => onRatingChanged?.call(value.round() == 0 ? null : value.round());

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return SizedBox(
      width: 240,
      height: 48,
      child: Material(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.m, left: AppSpacing.l),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: SaText(rating?.toString() ?? '—', style: AppTextStyle.bodyBold),
              ),
              Expanded(
                child: Semantics(
                  label: t.titleDetail.rating.my,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: _StarThumbShape(
                        color: context.colors.primary,
                        iconColor: context.colors.onPrimary,
                        disabledColor: context.colors.surfaceContainerHighest,
                        disabledIconColor: context.colors.onSurfaceVariant,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                      tickMarkShape: SliderTickMarkShape.noTickMark,
                    ),
                    child: Slider(
                      max: 10,
                      divisions: 10,
                      value: (rating ?? 0).toDouble(),
                      label: rating?.toString() ?? t.titleDetail.rating.reset,
                      semanticFormatterCallback: (value) =>
                          value == 0 ? t.titleDetail.rating.reset : value.round().toString(),
                      onChanged: onRatingChanged == null ? null : _change,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StarThumbShape extends SliderComponentShape {
  const _StarThumbShape({
    required this.color,
    required this.iconColor,
    required this.disabledColor,
    required this.disabledIconColor,
  });

  final Color color;
  final Color iconColor;
  final Color disabledColor;
  final Color disabledIconColor;

  static final _star = Path()
    ..moveTo(0, -1)
    ..lineTo(0.294, -0.405)
    ..lineTo(0.951, -0.309)
    ..lineTo(0.476, 0.155)
    ..lineTo(0.588, 0.809)
    ..lineTo(0, 0.5)
    ..lineTo(-0.588, 0.809)
    ..lineTo(-0.476, 0.155)
    ..lineTo(-0.951, -0.309)
    ..lineTo(-0.294, -0.405)
    ..close();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.fromRadius(16);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final radius = 14 + 2 * activationAnimation.value;
    final paint = Paint()..color = Color.lerp(disabledColor, color, enableAnimation.value)!;
    final canvas = context.canvas..drawCircle(center, radius, paint);
    paint.color = Color.lerp(disabledIconColor, iconColor, enableAnimation.value)!;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(radius * 0.55)
      ..drawPath(_star, paint)
      ..restore();
  }
}
