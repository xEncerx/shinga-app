import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays source scores and an immediate personal-rating editor.
class TitleDetailRatingSection extends StatelessWidget {
  /// Creates the wide rating region.
  const TitleDetailRatingSection({
    super.key,
    this.rating,
    this.scoredBy,
    this.userRating,
    this.onRatingChanged,
  });

  /// Source score.
  final double? rating;

  /// Source score count.
  final int? scoredBy;

  /// Nullable personal score.
  final int? userRating;

  /// Receives immediate personal selection; null disables editing.
  final ValueChanged<int?>? onRatingChanged;

  Future<void> _open(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => _RatingDialog(current: userRating, onSelected: onRatingChanged!),
  );

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        if (rating != null)
          SaText(
            rating!.toStringAsFixed(2),
            style: AppTextStyle.titleL.copyWith(color: context.appColors.ratingColor),
          ),
        if (scoredBy != null)
          SaText(
            t.titleDetail.rating.totalScores(scores: numberFormatter.format(scoredBy)),
            style: AppTextStyle.body,
          ),
        SaPrimaryButton(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
          onPressed: onRatingChanged == null ? null : () => _open(context),
          child: SaText(
            userRating == null
                ? t.titleDetail.rating.scoreButton
                : t.titleDetail.rating.userScore(score: userRating!),
          ),
        ),
      ],
    );
  }
}

class _RatingDialog extends StatelessWidget {
  const _RatingDialog({required this.current, required this.onSelected});
  final int? current;
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return SaAppDialog(
      title: SaText(t.titleDetail.rating.dialogTitle),
      constraints: const BoxConstraints(maxWidth: 640),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            spacing: AppSpacing.s,
            children: [
              _RatingChoice(value: null, selected: current == null, onSelected: onSelected),
              for (var value = 1; value <= 10; value++)
                _RatingChoice(value: value, selected: current == value, onSelected: onSelected),
            ],
          ),
        ),
      ),
    );
  }
}

class _RatingChoice extends StatelessWidget {
  const _RatingChoice({required this.value, required this.selected, required this.onSelected});

  final int? value;
  final bool selected;
  final ValueChanged<int?> onSelected;

  void _select(BuildContext context) {
    onSelected(value);
    context.router.pop();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    label: value == null ? Translations.of(context).titleDetail.rating.reset : value.toString(),
    child: SaFloatingActionButton(
      size: 48,
      backgroundColor: selected
          ? context.colors.primaryContainer
          : context.colors.surfaceContainerHighest,
      onPressed: () => _select(context),
      child: value == null
          ? const SaIcon(icon: SaIconSource.material(Icons.restart_alt_rounded))
          : SaText(value.toString(), style: AppTextStyle.bodyBold),
    ),
  );
}
