import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/widgets.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays stable metadata with independently observed personal controls.
class TitleDetailWideLayout extends StatelessWidget {
  /// Creates the wide composition without acquiring source data.
  const TitleDetailWideLayout({
    required this.data,
    required this.onBookmarkPressed,
    this.onEdit,
    super.key,
  });

  /// Immutable effective metadata.
  final TitleDetailMetadata data;

  /// Opens the shared bookmark dialog.
  final VoidCallback onBookmarkPressed;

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
    final t = Translations.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: const SaBackButton(),
        actions: [
          if (onEdit != null)
            SaIconButton(
              tooltip: t.library.metadataEditor.title,
              onPressed: onEdit,
              icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.edit04)),
            ),
          BlocSelector<TitleDetailCubit, TitleDetailState, bool>(
            selector: (state) => state.status == TitleDetailStatus.loading,
            builder: (context, loading) => SaIconButton(
              tooltip: t.common.refresh,
              onPressed: loading ? null : () => _refresh(context),
              icon: const SaIcon(
                icon: SaIconSource.huge(HugeIconsStrokeRounded.refresh04, strokeWidth: 2),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          SizedBox(
            height: 300,
            child: TitleDetailImmersiveCover(cover: cover, useCache: data.isSaved),
          ),
          SafeArea(
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.m),
              child: Row(
                spacing: AppSpacing.m,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 220,
                    child: Column(
                      spacing: AppSpacing.m,
                      children: [
                        LibraryCoverImage(cover: cover, decodeWidth: 256, useCache: data.isSaved),
                        TitleDetailReadingSection(title: title),
                        SaTextButton(
                          onPressed: onBookmarkPressed,
                          child: SaText(
                            t.titleDetail.bookmarkDialog.title,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      spacing: AppSpacing.m,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: SaText(
                                title,
                                style: AppTextStyle.h5,
                              ),
                            ),
                            TitleDetailPersonalRating(
                              wide: true,
                              rating: source.rating,
                              scoredBy: source.scoredBy,
                            ),
                          ],
                        ),
                        TitleDetailWideInfoSection(
                          type: data.value(LibraryField.type, locale),
                          status: data.value(LibraryField.publicationStatus, locale),
                          chapters: data.value(LibraryField.chapterCount, locale),
                          volumes: data.value(LibraryField.volumeCount, locale),
                          views: source.views,
                          releasedAt: data.value(LibraryField.publicationStart, locale),
                          endedAt: data.value(LibraryField.publicationEnd, locale),
                        ),
                        if (aliases.isNotEmpty) TitleDetailAltNames(names: aliases),
                        if (genres.isNotEmpty) TitleDetailGenres(genres: genres),
                        if (categories.isNotEmpty) TitleDetailCategories(categories: categories),
                        if (authors.isNotEmpty) TitleDetailAuthors(authors: authors),
                        if (description != null) TitleDetailDescription(description: description),
                        const TitleDetailNoteSection(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
