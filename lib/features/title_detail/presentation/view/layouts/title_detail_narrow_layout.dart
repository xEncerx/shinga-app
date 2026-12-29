import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/widgets.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays narrow metadata with pull-to-refresh on the page scroll.
class TitleDetailNarrowLayout extends StatelessWidget {
  /// Creates a composition with page-owned menu navigation.
  const TitleDetailNarrowLayout({
    required this.data,
    this.onMenuPressed,
    this.onEdit,
    this.onRefresh,
    this.personalRating,
    this.reading,
    this.note,
    this.headerAction,
    this.candidateAction,
    super.key,
  });

  /// Immutable effective metadata.
  final TitleDetailMetadata data;

  /// Opens the narrow action menu.
  final VoidCallback? onMenuPressed;

  /// Opens metadata editing for saved membership.
  final VoidCallback? onEdit;

  /// Refreshes the current title when available.
  final Future<void> Function()? onRefresh;

  /// Optional personal rating presentation.
  final Widget? personalRating;

  /// Optional reading actions.
  final Widget? reading;

  /// Optional personal note presentation.
  final Widget? note;

  /// Optional page-owned header action.
  final Widget? headerAction;

  /// Candidate-specific selection action.
  final Widget? candidateAction;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final locale = LocaleTag.tryParse(t.$meta.locale.languageTag)!;
    final cover = data.value(MetadataField.cover, locale);
    final title = data.value(MetadataField.title, locale)!;
    final aliases = data.value(MetadataField.alternativeTitles, locale) ?? const <String>[];
    final genres = data.value(MetadataField.genres, locale) ?? const <String>[];
    final categories = data.value(MetadataField.categories, locale) ?? const <String>[];
    final authors = data.value(MetadataField.authors, locale) ?? const <String>[];
    final description = data.value(MetadataField.description, locale);
    final source = data.sourceDetails;
    return Scaffold(
      floatingActionButton: onMenuPressed == null
          ? null
          : SaFloatingActionButton(
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              onPressed: onMenuPressed,
              child: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.menu01)),
            ),
      body: SafeArea(
        child: Builder(
          builder: (context) {
            final scroll = SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Stack(
                children: [
                  SizedBox(
                    height: 200,
                    child: TitleDetailImmersiveCover(
                      cover: cover,
                      entryId: data.entryId,
                      useCache: data.isSaved,
                    ),
                  ),
                  Positioned(
                    top: AppSpacing.s8,
                    left: AppSpacing.s8,
                    child: SaBackButton(onPressed: () => Navigator.of(context).maybePop()),
                  ),
                  if (headerAction != null)
                    Positioned(top: AppSpacing.s8, right: 56, child: headerAction!),
                  if (onEdit != null)
                    Positioned(
                      top: AppSpacing.s8,
                      right: AppSpacing.s8,
                      child: SaIconButton.standard(
                        tooltip: t.library.metadataEditor.title,
                        onPressed: onEdit,
                        icon: AppIcons.edit,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.s12)
                        .copyWith(bottom: 64, top: kToolbarHeight),
                    child: Column(
                      spacing: AppSpacing.s12,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: Column(
                            spacing: AppSpacing.s8,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              TitleDetailLocalizableName(
                                name: title,
                                altNames: aliases,
                                russianName: data.titleForLanguage(LocaleTag.tryParse('ru')!),
                                englishName: data.titleForLanguage(LocaleTag.tryParse('en')!),
                              ),
                              if (source.rating != null || source.scoredBy != null)
                                Wrap(
                                  spacing: AppSpacing.s8,
                                  runSpacing: AppSpacing.s8,
                                  children: [
                                    if (source.rating case final rating?)
                                      TitleDetailRatingBadge(rating: rating),
                                    if (source.scoredBy case final scoredBy?)
                                      TitleDetailScoredByBadge(scoredBy: scoredBy),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        Row(
                          spacing: AppSpacing.s12,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LibraryCoverImage(
                              cover: cover,
                              height: 220,
                              decodeWidth: 256,
                              entryId: data.entryId,
                              useCache: data.isSaved,
                            ),
                            Expanded(
                              child: TitleDetailNarrowInfoSection(
                                type: data.value(MetadataField.type, locale),
                                status: data.value(MetadataField.publicationStatus, locale),
                                chapters: data.value(MetadataField.chapterCount, locale),
                                volumes: data.value(MetadataField.volumeCount, locale),
                                views: source.views,
                                releasedAt: data.value(MetadataField.publicationStart, locale),
                                endedAt: data.value(MetadataField.publicationEnd, locale),
                              ),
                            ),
                          ],
                        ),
                        ?personalRating,
                        ?reading,
                        ?candidateAction,
                        if (genres.isNotEmpty) TitleDetailGenres(genres: genres),
                        if (categories.isNotEmpty) TitleDetailCategories(categories: categories),
                        if (authors.isNotEmpty) TitleDetailAuthors(authors: authors),
                        if (description != null) TitleDetailDescription(description: description),
                        if (note != null) ...[const SaDivider(), note!],
                      ],
                    ),
                  ),
                ],
              ),
            );
            return onRefresh == null
                ? scroll
                : RefreshIndicator(onRefresh: onRefresh!, child: scroll);
          },
        ),
      ),
    );
  }
}
