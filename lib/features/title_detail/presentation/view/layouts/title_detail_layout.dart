import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/widgets.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared presentation for the library and transfer preview. Reflowing keeps
/// the same scroll view and expansion state for the metadata sections.
class TitleDetailLayout extends StatelessWidget {
  /// The preview only supplies [data] and [candidateAction].
  const TitleDetailLayout({
    required this.data,
    this.onEdit,
    this.onRefresh,
    this.refreshAction,
    this.headerAction,
    this.reading,
    this.bookmark,
    this.personalRating,
    this.onMenuPressed,
    this.note,
    this.candidateAction,
    super.key,
  });

  /// Effective snapshot.
  final TitleDetailMetadata data;

  /// Opens metadata editing.
  final VoidCallback? onEdit;

  /// Pull to refresh.
  final Future<void> Function()? onRefresh;

  /// Toolbar refresh action.
  final Widget? refreshAction;

  /// Transfer and conflict controls.
  final Widget? headerAction;

  /// Reading controls.
  final Widget? reading;

  /// Wide bookmark selector.
  final Widget? bookmark;

  /// Personal rating display or action.
  final Widget? personalRating;

  /// Opens the compact personal menu.
  final VoidCallback? onMenuPressed;

  /// Personal note.
  final Widget? note;

  /// Transfer preview action.
  final Widget? candidateAction;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final detailT = t.titleDetail;
    final locale = LocaleTag.tryParse(t.$meta.locale.languageTag)!;
    final cover = data.value(MetadataField.cover, locale);
    final wide = context.isTabletOrLarger;
    final poster = LibraryCoverImage(
      cover: cover,
      entryId: data.entryId,
      useCache: data.isSaved,
      decodeWidth: 256,
    );
    final name = TitleDetailLocalizableName(
      name: data.value(MetadataField.title, locale)!,
      altNames: data.names(locale),
      wide: wide,
    );
    final stats = TitleDetailStats(data: data, locale: locale, compact: !wide);
    final source = data.sourceDetails;
    final score = TitleDetailRatingSection(
      rating: source.rating,
      scoredBy: source.scoredBy,
      personal: wide ? personalRating : null,
    );
    final edge = wide ? AppSpacing.s24 : AppSpacing.s16;
    final scroll = SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        edge,
        AppSpacing.s8,
        edge,
        wide || onMenuPressed == null ? AppSpacing.s24 : 96,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final side = context.isDesktop ? 216.0 : 188.0;
              final gap = wide ? AppSpacing.s24 : AppSpacing.s16;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(
                    width: wide ? side : width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.s12,
                      children: [
                        if (wide) ...[
                          poster,
                          ?reading,
                          ?bookmark,
                          ?candidateAction,
                        ] else ...[
                          name,
                          Row(
                            spacing: AppSpacing.s16,
                            children: [
                              SizedBox(width: (width * .36).clamp(0, 164), child: poster),
                              Expanded(child: stats),
                            ],
                          ),
                          ?personalRating,
                          ?reading,
                          ?candidateAction,
                        ],
                      ],
                    ),
                  ),
                  SizedBox(
                    width: wide ? width - side - gap : width,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppSpacing.s20,
                      children: [
                        if (wide) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppSpacing.s12,
                            children: [
                              Expanded(child: name),
                              if (source.rating != null ||
                                  source.scoredBy != null ||
                                  personalRating != null)
                                ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: (width - side - gap) * .4),
                                  child: score,
                                ),
                            ],
                          ),
                          stats,
                        ],
                        for (final (field, label, limit) in [
                          (MetadataField.genres, detailT.genres, 15),
                          (MetadataField.categories, detailT.categories, 15),
                          (MetadataField.authors, detailT.authors, null),
                        ])
                          if (data.value(field, locale) case final items? when items.isNotEmpty)
                            SaSection(
                              key: ValueKey(field),
                              title: SaText(label, style: AppTextStyle.titleMedium),
                              child: SaChipGroup(
                                maxVisibleChips: limit,
                                expandButtonLabel: detailT.common.showMoreChips,
                                collapseButtonLabel: detailT.common.showLessChips,
                                chips: [for (final item in items) SaChip(label: item, tonal: true)],
                              ),
                            ),
                        if (data.value(MetadataField.description, locale) case final description?
                            when description.isNotEmpty)
                          TitleDetailDescription(
                            key: ValueKey(description),
                            description: description,
                          ),
                        ?note,
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    return Scaffold(
      floatingActionButton: wide || onMenuPressed == null
          ? null
          : SaFloatingActionButton(
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              onPressed: onMenuPressed,
              child: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.menu01)),
            ),
      body: Stack(
        children: [
          SizedBox(
            height: 300,
            child: TitleDetailImmersiveCover(
              cover: cover,
              entryId: data.entryId,
              useCache: data.isSaved,
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s8,
                    vertical: AppSpacing.s4,
                  ),
                  child: Row(
                    spacing: AppSpacing.s4,
                    children: [
                      SaBackButton(onPressed: () => Navigator.of(context).maybePop()),
                      const Spacer(),
                      ?headerAction,
                      if (onEdit != null)
                        SaIconButton.standard(
                          tooltip: t.library.metadataEditor.title,
                          onPressed: onEdit,
                          icon: AppIcons.edit,
                        ),
                      ?refreshAction,
                    ],
                  ),
                ),
                Expanded(
                  child: onRefresh == null
                      ? scroll
                      : RefreshIndicator(onRefresh: onRefresh!, child: scroll),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
