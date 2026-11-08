import 'package:shinga/data/database/app_database.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';

/// Maps durable app history without exposing Drift to presentation.
final class SearchHistoryRepositoryImpl implements SearchHistoryRepository {
  /// Allows a deterministic clock for recency regressions.
  SearchHistoryRepositoryImpl(this._dao, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SearchHistoryDao _dao;
  final DateTime Function() _now;

  @override
  Stream<List<SearchHistoryEntry>> watch(SearchScope scope) => _dao
      .watchScope(scope.storageKey)
      .map(
        (rows) => List.unmodifiable(rows.map((row) => SearchHistoryEntry(row.query, row.usedAt))),
      );

  @override
  Future<void> record(SearchScope scope, String query) =>
      _dao.record(scope.storageKey, query, _now().toUtc());

  @override
  Future<void> delete(SearchScope scope, String query) => _dao.deleteQuery(scope.storageKey, query);

  @override
  Future<void> clear(SearchScope scope) => _dao.clearScope(scope.storageKey);
}
