import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

final class SourceProvider extends SourceProviderBase {
  @override
  Future<SourceSearchSchema> getSearchSchema() async {
    return SourceSearchSchema(
      types: const [TitleType.manga, TitleType.oneshot],
      statuses: const [TitleStatus.ongoing, TitleStatus.finished],
      genres: const [TitleGenre.action],
      categories: const [TitleCategory.fullColor],
      sorts: const [SourceSort.relevance, SourceSort.updated],
      yearRange: SourceIntRange(min: 1900, max: 2100),
    );
  }

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    return SourceSearchResult(
      items: [_preview()],
      nextContinuation: request.continuation == null ? 'page-2' : null,
    );
  }

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async {
    final preview = _preview();
    if (id.value != preview.id.value) throw const SourceNotFoundException();
    return SourceTitleDetails(
      id: id,
      title: preview.title,
      cover: preview.cover,
      status: preview.status,
      type: TitleType.manga,
      altNames: <LocaleTag, List<String>>{
        _english(): const ['Minimal Source Title'],
      },
      chapters: 12,
      rating: 8.5,
      releasedAt: DateTime.parse('2024-01-01T00:00:00.000Z'),
      genres: const [TitleGenre.action],
      categories: const [TitleCategory.fullColor],
      authors: const ['Shinga'],
      description: LocalizedText(
        <LocaleTag, String>{_english(): 'A complete Plugin API v1 example.'},
      ),
    );
  }

  @override
  Future<SourceHome> getHome() async {
    return SourceHome([
      SourceHomeSection(
        id: 'latest',
        title: LocalizedText(<LocaleTag, String>{_english(): 'Latest'}),
        kind: SourceHomeSectionKind.latest,
        layout: SourceHomeSectionLayout.carousel,
        items: [_preview()],
      ),
    ]);
  }

  @override
  Future<Uri> getInitialReadUrl(SourceTitleId id) async {
    if (id.value != _preview().id.value) throw const SourceNotFoundException();
    return Uri.parse('https://example.com/read/minimal-title');
  }
}

LocaleTag _english() => LocaleTag.tryParse('en')!;

SourceTitlePreview _preview() => SourceTitlePreview(
  id: SourceTitleId('minimal-title'),
  title: LocalizedText(<LocaleTag, String>{_english(): 'Minimal Title'}),
  cover: SourceCover(
    thumbnailUrl: Uri.parse('https://example.com/minimal-thumb.jpg'),
  ),
  status: TitleStatus.ongoing,
);
