import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Full source-details dependency; local projections never invoke it.
abstract interface class LibrarySources {
  /// Resolves the installed reader capability for a logical source.
  Future<SourceResult<Uri>> readUrl(SourceKey key, PluginCancellationToken cancellation);

  /// Resolves current-installation metadata or a stable source failure.
  Future<SourceResult<CatalogTitleDetails>> fetch(
    SourceKey key, {
    PluginCancellationToken? cancellation,
  });
}
