import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Source rating and optional personal action.
class TitleDetailRatingSection extends StatelessWidget {
  /// Also used by source-only previews.
  const TitleDetailRatingSection({
    required this.rating,
    required this.scoredBy,
    this.personal,
    super.key,
  });

  /// Source score.
  final double? rating;

  /// Source vote count.
  final int? scoredBy;

  /// Personal rating control on wide layouts.
  final Widget? personal;

  @override
  Widget build(BuildContext context) {
    final color = context.appColors.ratingColor;
    return Column(
      crossAxisAlignment: context.isPhone ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      spacing: AppSpacing.s4,
      children: [
        if (rating != null)
          SaText.icon(
            rating!.toStringAsFixed(2),
            icon: const SaIconSource.huge(HugeIconsStrokeRounded.star),
            iconColor: color,
            style: AppTextStyle.titleLarge.copyWith(color: color),
          ),
        if (scoredBy != null)
          SaText(
            context.t.titleDetail.rating.totalScores(scores: numberFormatter.format(scoredBy)),
            style: AppTextStyle.bodySmall.copyWith(color: context.colors.onSurfaceVariant),
          ),
        ?personal,
      ],
    );
  }
}

/// Entry point for the wide rating picker.
class TitleDetailRatingButton extends StatelessWidget {
  /// Displays the saved or pending rating.
  const TitleDetailRatingButton({required this.rating, super.key});

  /// Personal score.
  final int? rating;

  Future<void> _open(BuildContext context) async {
    final owner = context.read<TitleDetailCubit>();
    final target = owner.state.data?.entry?.target;
    if (target == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _RatingDialog(
        current: rating,
        onSelected: (value) {
          final entry = owner.state.data?.entry;
          if (entry?.target.id == target.id && entry?.target.binding == target.binding) {
            owner.rate(value);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ratingT = context.t.titleDetail.rating;
    return SaButton.filled(
      size: SaButtonSize.xSmall,
      onPressed: () => _open(context),
      label: SaText(rating == null ? ratingT.scoreButton : ratingT.userScore(score: rating!)),
    );
  }
}

class _RatingDialog extends StatefulWidget {
  const _RatingDialog({required this.current, required this.onSelected});
  final int? current;
  final ValueChanged<int?> onSelected;

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  late int? _current = widget.current;
  int _revision = 0;

  Future<void> _select(int? value) async {
    final revision = ++_revision;
    setState(() => _current = value);
    widget.onSelected(value);
    await Future<void>.delayed(AppMotion.feedback(context));
    if (mounted && revision == _revision && ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final ratingT = t.titleDetail.rating;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final count = context.isTabletOrLarger && scale <= 1.25
        ? 10
        : MediaQuery.sizeOf(context).width >= 200 * scale
        ? 5
        : 2;
    return SaAppDialog(
      title: Row(
        children: [
          Expanded(child: SaText(ratingT.my, textAlign: TextAlign.start)),
          SaIconButton.standard(
            tooltip: t.common.close,
            icon: AppIcons.close,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      insetPadding: const EdgeInsets.all(AppSpacing.s12),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.s4,
          children: [
            for (var start = 1; start <= 10; start += count)
              Row(
                spacing: AppSpacing.s4,
                children: [
                  for (var value = start; value < start + count; value++)
                    Expanded(
                      child: Semantics(
                        selected: value == _current,
                        child: AnimatedContainer(
                          duration: AppMotion.feedback(context),
                          decoration: BoxDecoration(
                            color: value == _current
                                ? context.colors.primary
                                : context.colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(
                              value == _current ? AppRadius.r24 : AppRadius.r12,
                            ),
                          ),
                          child: SaButton.text(
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 48),
                            ),
                            onPressed: () => _select(value),
                            label: SaText(
                              '$value',
                              style: AppTextStyle.titleSmall.copyWith(
                                color: value == _current
                                    ? context.colors.onPrimary
                                    : context.colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.start,
      actions: [
        if (widget.current != null)
          SaButton.text(onPressed: () => _select(null), label: SaText(ratingT.reset)),
      ],
    );
  }
}
