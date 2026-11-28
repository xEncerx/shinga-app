import 'package:flutter_bloc/flutter_bloc.dart';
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
    required this.onMenuPressed,
    this.onEdit,
    super.key,
  });

  /// Immutable effective metadata.
  final TitleDetailMetadata data;

  /// Opens the narrow action menu.
  final VoidCallback onMenuPressed;

  /// Opens metadata editing for saved membership.
  final VoidCallback? onEdit;

  Future<void> _refresh(BuildContext context) => context.read<TitleDetailCubit>().refresh();

  @override
  Widget build(BuildContext context) {
    final locale = LocaleTag.tryParse(Translations.of(context).$meta.locale.languageTag)!;
    final cover = data.value(LibraryField.cover, locale);
    final title = data.value(LibraryField.title, locale)!;
    final aliases = data.value(LibraryField.alternativeTitles, locale) ?? const <String>[];
    final genres = data.value(LibraryField.genres, locale) ?? const <String>[];
    final categories = data.value(LibraryField.categories, locale) ?? const <String>[];
    final authors = data.value(LibraryField.authors, locale) ?? const <String>[];
    final description = data.value(LibraryField.description, locale);
    final source = data.sourceDetails;
    return Scaffold(
      floatingActionButton: SaFloatingActionButton(
        onPressed: onMenuPressed,
        child: const SaIcon(icon: SaIconSource.material(Icons.menu_rounded)),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _refresh(context),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Stack(
              children: [
                SizedBox(
                  height: 200,
                  child: TitleDetailImmersiveCover(cover: cover, useCache: data.isSaved),
                ),
                const Positioned(top: AppSpacing.s, left: AppSpacing.s, child: SaBackButton()),
                if (onEdit != null)
                  Positioned(
                    top: AppSpacing.s,
                    right: AppSpacing.s,
                    child: SaIconButton(
                      tooltip: Translations.of(context).library.metadataEditor.title,
                      onPressed: onEdit,
                      icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.edit04)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.m)
                      .copyWith(bottom: 64, top: kToolbarHeight),
                  child: Column(
                    spacing: AppSpacing.m,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Column(
                          spacing: AppSpacing.s,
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
                                spacing: AppSpacing.s,
                                runSpacing: AppSpacing.s,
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
                        spacing: AppSpacing.m,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LibraryCoverImage(
                            cover: cover,
                            height: 220,
                            decodeWidth: 256,
                            useCache: data.isSaved,
                          ),
                          Expanded(
                            child: TitleDetailNarrowInfoSection(
                              type: data.value(LibraryField.type, locale),
                              status: data.value(LibraryField.publicationStatus, locale),
                              chapters: data.value(LibraryField.chapterCount, locale),
                              volumes: data.value(LibraryField.volumeCount, locale),
                              views: source.views,
                              releasedAt: data.value(LibraryField.publicationStart, locale),
                              endedAt: data.value(LibraryField.publicationEnd, locale),
                            ),
                          ),
                        ],
                      ),
                      const TitleDetailPersonalRating(),
                      TitleDetailReadingSection(title: title),
                      if (genres.isNotEmpty) TitleDetailGenres(genres: genres),
                      if (categories.isNotEmpty) TitleDetailCategories(categories: categories),
                      if (authors.isNotEmpty) TitleDetailAuthors(authors: authors),
                      if (description != null) TitleDetailDescription(description: description),
                      const SaDivider(),
                      const TitleDetailNoteSection(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
