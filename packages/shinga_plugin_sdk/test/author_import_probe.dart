import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

Future<void> main() async {
  final SourceProviderBase provider = _ProbeProvider();
  final request = SourceSearchRequest(
    filters: SourceCanonicalFilters(
      types: const [TitleType.manga],
      statuses: const [TitleStatus.ongoing],
      genres: const [TitleGenre.action],
      categories: const [TitleCategory.fullColor],
    ),
    sort: const SourceSortSelection(
      sort: SourceSort.relevance,
      direction: SourceSortDirection.ascending,
    ),
  );
  await provider.search(request);
}

final class _ProbeProvider extends SourceProviderBase {
  @override
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async {
    throw const SourceNotFoundException();
  }

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    return SourceSearchResult(items: const []);
  }
}
