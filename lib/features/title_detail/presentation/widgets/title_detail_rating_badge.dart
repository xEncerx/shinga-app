import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that displays the rating badge for a title.
class TitleDetailRatingBadge extends StatelessWidget {
  /// Creates a [TitleDetailRatingBadge] widget.
  const TitleDetailRatingBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return SaChip(
      label: 9.009.toStringAsFixed(2),
      leadingIcon: const SaIconSource.material(Icons.star_rounded),
      color: context.appColors.ratingColor,
      textStyle: AppTextStyle.bodyBold.copyWith(
        color: context.appColors.ratingColor.foreground(context),
      ),
    );
  }
}
