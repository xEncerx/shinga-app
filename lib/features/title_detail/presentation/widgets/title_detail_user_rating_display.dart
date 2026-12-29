import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays the user's rating for a title.
class TitleDetailUserRatingDisplay extends StatelessWidget {
  /// Creates a [TitleDetailUserRatingDisplay] widget.
  const TitleDetailUserRatingDisplay({super.key, this.rating});

  /// Saved personal rating, or null when unrated.
  final int? rating;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final ratingColors = context.appColors.ratingColor;
    final userRating = rating;

    return userRating != null
        ? Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SaIconText(
                label: SaText(t.titleDetail.rating.my, style: AppTextStyle.bodyMedium.emphasized),
                icon: const SaIcon(
                  icon: SaIconSource.huge(HugeIconsStrokeRounded.starCircle),
                ),
              ),
              SaIconText(
                label: SaText(
                  userRating.toString(),
                  style: AppTextStyle.bodyMedium.emphasized.copyWith(
                    color: ratingColors,
                  ),
                ),
                icon: SaIcon(
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.star),
                  color: ratingColors,
                  size: 20,
                ),
              ),
            ],
          )
        : const SizedBox.shrink();
  }
}
