import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/extensions/json1.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/library/data/library_bookmark_keys.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:sqlite3/common.dart' show CommonDatabase;

part 'app_database.g.dart';
part 'package:shinga/features/settings/data/storage/app_settings_dao.dart';
part 'package:shinga/features/library/data/storage/library_daos.dart';
part 'package:shinga/features/search/data/storage/search_history_dao.dart';
part 'package:shinga/features/settings/data/storage/ad_blocker_filter_subscriptions_table.dart';
part 'package:shinga/features/settings/data/storage/app_settings_table.dart';
part 'package:shinga/features/library/data/storage/library_tables.dart';
part 'package:shinga/features/library/data/storage/library_database_setup.dart';

/// App-owned persistence, independent of plugin-private databases and caches.
@DriftDatabase(
  tables: [
    AppSettingsTable,
    AdBlockerFilterSubscriptionsTable,
    SearchHistoryTable,
    LibraryBookmarksTable,
    LibrarySnapshotsTable,
    LibraryAssetsTable,
    LibraryEntriesTable,
    LibraryUserStateTable,
    LibraryOverridesTable,
    LibraryChangesTable,
    LibraryAssetOperationsTable,
    LibraryAssetRetentionsTable,
    LibrarySnapshotRetentionsTable,
  ],
  daos: [
    AppSettingsDao,
    SearchHistoryDao,
    LibraryEntriesDao,
    LibraryBookmarksDao,
    LibraryAssetsDao,
    LibraryChangesDao,
  ],
)
final class AppDatabase extends _$AppDatabase {
  /// Allows a real SQLite executor without platform-directory discovery.
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  /// Shares native connection setup between production and injected executors.
  ///
  /// Only scalar names are decoded; filtering, ordering and limiting stay in SQL.
  static final DriftNativeOptions nativeOptions = DriftNativeOptions(
    setup: _setupLibraryFunctions,
    databaseDirectory: () async {
      final support = await getApplicationSupportDirectory();
      final directory = Directory.fromUri(support.uri.resolve('shinga/database/'));
      await directory.create(recursive: true);
      return directory;
    },
  );

  @override
  int get schemaVersion => 1;

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    ...super.allSchemaEntities,
    ..._libraryBuiltinGuards,
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => transaction(() async {
      await migrator.createAll();
      await _seedLibrary(this);
      // Drift's later version publication is outside its opening callbacks.
      // Commit the fresh version with objects/seeds so reopening cannot repeat
      // non-idempotent schema initialization after a postcommit interruption.
      await customStatement('PRAGMA user_version = 1');
    }),
    onUpgrade: (_, from, to) async {
      throw StateError('Unsupported database schema $from -> $to');
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  static QueryExecutor _openConnection() => driftDatabase(
    name: 'shinga',
    native: nativeOptions,
  );
}
