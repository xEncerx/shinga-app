/// Durable search identity, independent of source installation handles.
final class SearchScope {
  /// Selects application-wide history.
  const SearchScope.global() : pluginId = null;

  /// Selects history for one logical plugin.
  const SearchScope.source(String this.pluginId);

  /// Null denotes global history.
  final String? pluginId;

  /// Collision-free storage identity.
  String get storageKey => pluginId == null ? 'global' : 'plugin:$pluginId';
}

/// A committed query with its last explicit use time.
final class SearchHistoryEntry {
  /// Retains exact query spelling and committed ordering.
  const SearchHistoryEntry(this.query, this.usedAt);

  /// Exact submitted text, without case folding.
  final String query;

  /// Last use time in UTC.
  final DateTime usedAt;
}

/// Scope-isolated durable history with a maximum of fifty exact queries.
abstract interface class SearchHistoryRepository {
  /// Watches committed newest-first entries in only this scope.
  Stream<List<SearchHistoryEntry>> watch(SearchScope scope);

  /// Atomically promotes a nonblank query and prunes its scope.
  Future<void> record(SearchScope scope, String query);

  /// Removes an exact query from only this scope.
  Future<void> delete(SearchScope scope, String query);

  /// Clears only this scope.
  Future<void> clear(SearchScope scope);
}
