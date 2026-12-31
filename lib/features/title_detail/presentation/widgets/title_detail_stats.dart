import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.description, required this.icon});

  final String label;
  final String description;
  final SaIconSource icon;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: description,
    excludeFromSemantics: true,
    child: Semantics(
      container: true,
      label: description,
      excludeSemantics: true,
      child: SaChip(label: label, leadingIcon: icon, tonal: true),
    ),
  );
}

/// A sparse, wrapping grid with compact source information beside the cover.
class TitleDetailStats extends StatelessWidget {
  /// Uses the same metadata projection as the title header.
  const TitleDetailStats({
    required this.data,
    required this.locale,
    required this.compact,
    super.key,
  });

  /// Effective metadata.
  final TitleDetailMetadata data;

  /// Active display language.
  final LocaleTag locale;

  /// Whether the source score belongs above the grid.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final detailT = t.titleDetail;
    final source = data.sourceDetails;
    final labels = [
      if (data.value(MetadataField.type, locale) case final type?) (detailT.type, type),
      if (data.value(MetadataField.publicationStatus, locale) case final status?)
        (detailT.status, status),
    ];
    final start = data.value(MetadataField.publicationStart, locale)?.year;
    final end = data.value(MetadataField.publicationEnd, locale)?.year;
    final items = [
      if (!compact) ...labels,
      if (data.value(MetadataField.chapterCount, locale) case final chapters?)
        (detailT.chapters, numberFormatter.format(chapters)),
      if (data.value(MetadataField.volumeCount, locale) case final volumes?)
        (t.library.details.volumes, numberFormatter.format(volumes)),
      if (source.views case final views?) (detailT.views, numberFormatter.format(views)),
      if (start != null)
        (detailT.year, end == null || start == end ? '$start' : '$start–$end')
      else if (end != null)
        (t.library.details.publicationEnd, '$end'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s12,
      children: [
        if (compact && labels.isNotEmpty)
          SaText(labels.map((label) => label.$2).join(' · '), style: AppTextStyle.titleMedium),
        if (compact && (source.rating != null || source.scoredBy != null))
          Wrap(
            spacing: AppSpacing.s6,
            runSpacing: AppSpacing.s6,
            children: [
              if (source.rating?.toStringAsFixed(2) case final score?)
                _Metric(
                  label: score,
                  description: detailT.rating.sourceScore(score: score),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.star),
                ),
              if (source.scoredBy case final count?)
                _Metric(
                  label: numberFormatter.format(count),
                  description: detailT.rating.sourceCount(count: count),
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.userGroup),
                ),
            ],
          ),
        if (items.isNotEmpty)
          SaCard(
            color: context.colors.surfaceContainer,
            padding: const EdgeInsets.all(AppSpacing.s12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final minWidth = MediaQuery.textScalerOf(context).scale(compact ? 72 : 88);
                final count = (constraints.maxWidth / minWidth).floor().clamp(
                  1,
                  compact && items.length > 2 ? 2 : items.length,
                );
                final columns = (items.length / (items.length / count).ceil()).ceil();
                return Wrap(
                  runSpacing: AppSpacing.s12,
                  children: [
                    for (final (label, value) in items)
                      SizedBox(
                        width: constraints.maxWidth / columns,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(end: AppSpacing.s4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppSpacing.s2,
                            children: [
                              SaText(
                                label,
                                style: AppTextStyle.labelMedium.copyWith(
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                              SaText(value, style: AppTextStyle.titleSmall),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}
