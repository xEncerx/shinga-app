import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

final class SourceProvider extends SourceProviderBase {
  @override
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    return SourceSearchResult(items: const []);
  }

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async {
    throw const SourceNotFoundException();
  }
}
