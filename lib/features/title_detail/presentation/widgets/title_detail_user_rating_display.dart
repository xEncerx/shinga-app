import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays the user's rating for a title.
class TitleDetailUserRatingDisplay extends StatelessWidget {
  /// Creates a [TitleDetailUserRatingDisplay] widget.
  const TitleDetailUserRatingDisplay({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final ratingColors = context.appColors.ratingColor;
    const userRating = 9.0;

    /// Remove it later when i did normal impl
    // ignore: unnecessary_null_comparison
    return userRating != null && userRating > 0
        ? Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SaIconText(
                label: SaText(t.titleDetail.rating.my, style: AppTextStyle.bodyBold),
                icon: const SaIcon(
                  icon: SaIconSource.huge(HugeIconsStrokeRounded.starCircle),
                ),
              ),
              SaIconText(
                label: SaText(
                  userRating.toStringAsFixed(0),
                  style: AppTextStyle.bodyBold.copyWith(
                    color: ratingColors,
                  ),
                ),
                icon: SaIcon(
                  icon: const SaIconSource.material(Icons.star),
                  color: ratingColors,
                  size: 20,
                ),
              ),
            ],
          )
        : const SizedBox.shrink();
  }
}
