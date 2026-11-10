import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';

/// Maps durable app history without exposing Drift to presentation.
final class SearchHistoryRepositoryImpl implements SearchHistoryRepository {
  /// Allows a deterministic clock for recency regressions.
  SearchHistoryRepositoryImpl(this._dao, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SearchHistoryDao _dao;
  final DateTime Function() _now;

  String _storageKey(SearchScope scope) =>
      scope.pluginId == null ? 'global' : 'plugin:${scope.pluginId}';

  @override
  Stream<List<SearchHistoryEntry>> watch(SearchScope scope) => _dao
      .watchScope(_storageKey(scope))
      .map(
        (rows) => List.unmodifiable(rows.map((row) => SearchHistoryEntry(row.query, row.usedAt))),
      );

  @override
  Future<void> record(SearchScope scope, String query) =>
      _dao.record(_storageKey(scope), query, _now().toUtc());

  @override
  Future<void> delete(SearchScope scope, String query) =>
      _dao.deleteQuery(_storageKey(scope), query);

  @override
  Future<void> clear(SearchScope scope) => _dao.clearScope(_storageKey(scope));
}
