import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Previews a nullable personal score and commits it when interaction ends.
class TitleDetailRatingSlider extends StatefulWidget {
  /// Uses zero only as the visual reset position.
  const TitleDetailRatingSlider({this.rating, this.onRatingChanged, super.key});

  /// Nullable personal score from one through ten.
  final int? rating;

  /// Receives null for reset and a score otherwise when interaction ends.
  final ValueChanged<int?>? onRatingChanged;

  @override
  State<TitleDetailRatingSlider> createState() => _TitleDetailRatingSliderState();
}

class _TitleDetailRatingSliderState extends State<TitleDetailRatingSlider> {
  double? _draftValue;

  @override
  void didUpdateWidget(TitleDetailRatingSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onRatingChanged == null) _draftValue = null;
  }

  void _preview(double value) {
    setState(() => _draftValue = value);
  }

  void _commit(double value) {
    setState(() => _draftValue = null);
    final rating = value.round();
    widget.onRatingChanged?.call(rating == 0 ? null : rating);
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final value = _draftValue ?? (widget.rating ?? 0).toDouble();
    final rating = value.round() == 0 ? null : value.round();
    return SizedBox(
      width: 240,
      height: 48,
      child: Material(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.r16),
        child: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.s12, left: AppSpacing.s16),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: SaText(rating?.toString() ?? '—', style: AppTextStyle.bodyMedium.emphasized),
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
                      value: value,
                      label: rating?.toString() ?? t.titleDetail.rating.reset,
                      semanticFormatterCallback: (value) =>
                          value == 0 ? t.titleDetail.rating.reset : value.round().toString(),
                      onChangeStart: widget.onRatingChanged == null ? null : _preview,
                      onChanged: widget.onRatingChanged == null ? null : _preview,
                      onChangeEnd: widget.onRatingChanged == null ? null : _commit,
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
