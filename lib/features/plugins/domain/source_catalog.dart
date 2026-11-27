import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Typed source operations independent of the host execution implementation.
abstract interface class SourceCatalogApi {
  /// Loads a source's home; cancellation does not transfer token ownership.
  Future<SourceResult<CatalogHome>> getHome(
    SourceReference source, {
    PluginCancellationToken? cancellation,
  });

  /// Loads a source's search schema.
  Future<SourceResult<CatalogSearchSchema>> getSearchSchema(
    SourceReference source, {
    PluginCancellationToken? cancellation,
  });

  /// Loads source-owned title details.
  Future<SourceResult<CatalogTitleDetails>> getTitle(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  });

  /// Loads the optional initial reader URL through the current plugin installation.
  ///
  /// Resolves by plugin ID and title ID.
  Future<SourceResult<Uri>> getInitialReadUrl(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  });

  /// Emits incremental global home data; cancellation releases the subscription's work.
  Stream<List<SourceLoadState<CatalogHome>>> watchGlobalHome();

  /// Opens a caller-owned global search session; the caller must close it.
  SourceSearchFlow openGlobalSearch(String query);

  /// Opens a caller-owned fixed-input local search session.
  SourceSearchFlow openLocalSearch(SourceReference source, CatalogSearchInput input);

  /// Creates a caller-owned replacement boundary that must be closed.
  SourceSearchReplacement createSearchController();
}

/// A fixed-input search with private pagination and caller-owned lifetime.
abstract interface class SourceSearchFlow {
  /// Fixed input for this session.
  CatalogSearchInput get input;

  /// Current immutable per-source states.
  List<SourceSearchState> get states;

  /// Emits current and subsequent snapshots.
  Stream<List<SourceSearchState>> watch();

  /// Requests one page for the specified source.
  Future<void> loadMore(SourceReference source);

  /// Cancels and drains active work; repeated calls share completion.
  Future<void> close();
}

/// Owns at most one search session and drains it before replacement.
abstract interface class SourceSearchReplacement {
  /// Replaces the current session with a global query.
  Future<SourceSearchFlow> replaceGlobal(String query);

  /// Replaces the current session with a local query.
  Future<SourceSearchFlow> replaceLocal(SourceReference source, CatalogSearchInput input);

  /// Stops replacement and releases the current session.
  Future<void> close();
}
