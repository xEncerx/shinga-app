import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocalizedText;
import 'package:shinga/i18n/extensions/locale_extensions.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that displays detailed information about a title.
class TitleDetailNarrowInfoSection extends StatelessWidget {
  /// Creates a [TitleDetailNarrowInfoSection] widget.
  const TitleDetailNarrowInfoSection({
    super.key,
    this.type,
    this.status,
    this.chapters,
    this.volumes,
    this.views,
    this.releasedAt,
    this.endedAt,
  });

  /// Localized publication type.
  final LocalizedText? type;

  /// Localized publication status.
  final LocalizedText? status;

  /// Available chapter count.
  final int? chapters;

  /// Available volume count.
  final int? volumes;

  /// Source view count.
  final int? views;

  /// Publication start date.
  final DateTime? releasedAt;

  /// Publication end date.
  final DateTime? endedAt;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    if (type == null &&
        status == null &&
        chapters == null &&
        volumes == null &&
        views == null &&
        releasedAt == null &&
        endedAt == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.s,
      children: [
        if (type != null)
          SaText(
            type!.resolveLocale(t),
            style: AppTextStyle.title.copyWith(
              color: context.appColors.lightGreen,
            ),
          ),
        if (status != null)
          SaText(
            status!.resolveLocale(t),
            style: AppTextStyle.title,
          ),
        if (chapters != null ||
            volumes != null ||
            views != null ||
            releasedAt != null ||
            endedAt != null)
          Wrap(
            spacing: AppSpacing.m,
            runSpacing: AppSpacing.s,
            children: [
              if (chapters != null)
                SaStatisticBox(
                  value: numberFormatter.format(chapters),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.file02),
                  description: t.titleDetail.chapters,
                ),
              if (volumes != null)
                SaStatisticBox(
                  value: numberFormatter.format(volumes),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.bookOpen02),
                  description: t.library.details.volumes,
                ),
              if (views != null)
                SaStatisticBox(
                  value: numberFormatter.format(views),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.chart01),
                  description: t.titleDetail.views,
                ),
              if (releasedAt != null)
                SaStatisticBox(
                  value: releasedAt!.year.toString(),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.calendar02),
                  description: t.titleDetail.year,
                ),
              if (endedAt != null)
                SaStatisticBox(
                  value: endedAt!.year.toString(),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.calendar02),
                  description: t.library.details.publicationEnd,
                ),
            ],
          ),
      ],
    );
  }
}
