import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that displays detailed information about a title.
class TitleDetailNarrowInfoSection extends StatelessWidget {
  /// Creates a [TitleDetailNarrowInfoSection] widget.
  const TitleDetailNarrowInfoSection({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final releasedAt = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.s,
      children: [
        SaText(
          'Title Type',
          style: AppTextStyle.title.copyWith(
            color: context.appColors.lightGreen,
          ),
        ),
        SaText(
          'Title Status',
          style: AppTextStyle.title,
        ),
        Wrap(
          spacing: AppSpacing.m,
          runSpacing: AppSpacing.s,
          children: [
            SaStatisticBox(
              value: 'Title Chapters',
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.file02),
              description: t.titleDetail.chapters,
            ),
            SaStatisticBox(
              // value: releasedAt != null ? releasedAt.year.toString() : '--',
              value: releasedAt.year.toString(),
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.calendar02),
              description: t.titleDetail.year,
            ),
          ],
        ),
      ],
    );
  }
}
