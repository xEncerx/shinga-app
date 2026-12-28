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
    this.onEdit,
    this.refreshAction,
    this.sideActions,
    this.rating,
    this.note,
    this.headerAction,
    this.candidateAction,
    super.key,
  });

  /// Immutable effective metadata.
  final TitleDetailMetadata data;

  /// Opens metadata editing.
  final VoidCallback? onEdit;

  /// Optional page-owned refresh control.
  final Widget? refreshAction;

  /// Reading and bookmark actions.
  final Widget? sideActions;

  /// Rating presentation.
  final Widget? rating;

  /// Personal note presentation.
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
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: SaBackButton(onPressed: () => Navigator.of(context).maybePop()),
        actions: [
          ?headerAction,
          if (onEdit != null)
            SaIconButton(
              tooltip: t.library.metadataEditor.title,
              onPressed: onEdit,
              icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.edit04)),
            ),
          ?refreshAction,
        ],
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
                        LibraryCoverImage(
                          cover: cover,
                          decodeWidth: 256,
                          entryId: data.entryId,
                          useCache: data.isSaved,
                        ),
                        ?sideActions,
                        ?candidateAction,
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
                            ?rating,
                          ],
                        ),
                        TitleDetailWideInfoSection(
                          type: data.value(MetadataField.type, locale),
                          status: data.value(MetadataField.publicationStatus, locale),
                          chapters: data.value(MetadataField.chapterCount, locale),
                          volumes: data.value(MetadataField.volumeCount, locale),
                          views: source.views,
                          releasedAt: data.value(MetadataField.publicationStart, locale),
                          endedAt: data.value(MetadataField.publicationEnd, locale),
                        ),
                        if (aliases.isNotEmpty) TitleDetailAltNames(names: aliases),
                        if (genres.isNotEmpty) TitleDetailGenres(genres: genres),
                        if (categories.isNotEmpty) TitleDetailCategories(categories: categories),
                        if (authors.isNotEmpty) TitleDetailAuthors(authors: authors),
                        if (description != null) TitleDetailDescription(description: description),
                        ?note,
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
