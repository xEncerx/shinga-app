part of 'package:shinga/data/database/app_database.dart';

/// App-owned exact queries; sequence breaks equal timestamp ties.
@DataClassName('SearchHistoryRow')
class SearchHistoryTable extends Table {
  /// Monotonic committed recency, including repeated queries.
  IntColumn get id => integer().autoIncrement()();

  /// Global or logical plugin identity.
  TextColumn get scope => text()();

  /// Exact query spelling.
  TextColumn get query => text()();

  /// Last explicit use time.
  DateTimeColumn get usedAt => dateTime()();

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {scope, query},
  ];
}

/// Owns atomic recurrence, retention and scope isolation.
@DriftAccessor(tables: [SearchHistoryTable])
final class SearchHistoryDao extends DatabaseAccessor<AppDatabase> with _$SearchHistoryDaoMixin {
  /// Shares the application's SQLite transaction owner.
  SearchHistoryDao(super.attachedDatabase);

  /// Watches newest committed queries with deterministic timestamp ties.
  Stream<List<SearchHistoryRow>> watchScope(String scope) =>
      (select(searchHistoryTable)
            ..where((row) => row.scope.equals(scope))
            ..orderBy([(row) => OrderingTerm.desc(row.id)]))
          .watch();

  /// Promotes exact recurrence and prunes within the same transaction.
  Future<void> record(String scope, String query, DateTime usedAt) async {
    if (query.trim().isEmpty) return;
    await transaction(() async {
      await deleteQuery(scope, query);
      await into(searchHistoryTable).insert(
        SearchHistoryTableCompanion.insert(
          scope: scope,
          query: query,
          usedAt: usedAt,
        ),
      );
      final expired =
          await (select(searchHistoryTable)
                ..where((row) => row.scope.equals(scope))
                ..orderBy([(row) => OrderingTerm.desc(row.id)])
                ..limit(-1, offset: 50))
              .get();
      if (expired.isNotEmpty) {
        await (delete(
          searchHistoryTable,
        )..where((row) => row.id.isIn(expired.map((row) => row.id)))).go();
      }
    });
  }

  /// Deletes an exact spelling in one scope.
  Future<void> deleteQuery(String scope, String query) async {
    await (delete(
      searchHistoryTable,
    )..where((row) => row.scope.equals(scope) & row.query.equals(query))).go();
  }

  /// Deletes only the selected scope.
  Future<void> clearScope(String scope) async {
    await (delete(searchHistoryTable)..where((row) => row.scope.equals(scope))).go();
  }
}
