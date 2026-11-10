import 'package:dotted_border/dotted_border.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocalizedText;
import 'package:shinga/i18n/extensions/locale_extensions.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that displays detailed information about a title in a wide layout.
class TitleDetailWideInfoSection extends StatelessWidget {
  /// Creates a [TitleDetailWideInfoSection] widget.
  const TitleDetailWideInfoSection({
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

    return DottedBorder(
      options: RoundedRectDottedBorderOptions(
        padding: const EdgeInsets.all(1),
        radius: const Radius.circular(AppRadius.l),
        color: context.colors.onSurfaceVariant.withValues(alpha: 0.8),
        dashPattern: [4, 4],
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(AppRadius.l),
        ),
        child: Wrap(
          children: [
            if (type != null)
              SaStatisticBox(
                value: type!.resolveLocale(t),
                description: t.titleDetail.type,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.library),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
            if (status != null)
              SaStatisticBox(
                value: status!.resolveLocale(t),
                description: t.titleDetail.status,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.status),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
            if (chapters != null)
              SaStatisticBox(
                value: numberFormatter.format(chapters),
                description: t.titleDetail.chapters,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.leftToRightListBullet),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
            if (volumes != null)
              SaStatisticBox(
                value: numberFormatter.format(volumes),
                description: t.library.details.volumes,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.bookOpen02),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
            if (views != null)
              SaStatisticBox(
                value: numberFormatter.format(views),
                description: t.titleDetail.views,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.chart01),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
            if (releasedAt != null)
              SaStatisticBox(
                value: releasedAt!.year.toString(),
                description: t.titleDetail.year,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.clock01),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
            if (endedAt != null)
              SaStatisticBox(
                value: endedAt!.year.toString(),
                description: t.library.details.publicationEnd,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.clock01),
                showBorder: false,
                iconAlignment: SaIconAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
              ),
          ],
        ),
      ),
    );
  }
}
