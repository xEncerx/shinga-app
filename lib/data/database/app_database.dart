import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/extensions/json1.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shinga/features/library/domain/library_models.dart';

part 'app_database.g.dart';
part 'package:shinga/data/database/daos/app_settings_dao.dart';
part 'package:shinga/data/database/daos/library_daos.dart';
part 'package:shinga/data/database/tables/ad_blocker_filter_subscriptions_table.dart';
part 'package:shinga/data/database/tables/app_settings_table.dart';
part 'package:shinga/data/database/tables/library_tables.dart';

/// App-owned persistence, independent of plugin-private databases and caches.
@DriftDatabase(
  tables: [
    AppSettingsTable,
    AdBlockerFilterSubscriptionsTable,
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
    LibraryEntriesDao,
    LibraryBookmarksDao,
    LibraryAssetsDao,
    LibraryChangesDao,
  ],
)
final class AppDatabase extends _$AppDatabase {
  /// Allows a real SQLite executor without platform-directory discovery.
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  static final List<Trigger> _builtinGuards = [
    Trigger(
      "CREATE TRIGGER library_builtin_no_delete BEFORE DELETE ON library_bookmarks WHEN OLD.builtin_key IS NOT NULL BEGIN SELECT RAISE(ABORT, 'builtin bookmark'); END",
      'library_builtin_no_delete',
    ),
    Trigger(
      "CREATE TRIGGER library_builtin_identity BEFORE UPDATE OF id, builtin_key ON library_bookmarks WHEN OLD.builtin_key IS NOT NEW.builtin_key OR OLD.id IS NOT NEW.id BEGIN SELECT RAISE(ABORT, 'bookmark identity'); END",
      'library_builtin_identity',
    ),
  ];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    ...super.allSchemaEntities,
    ..._builtinGuards,
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => transaction(() async {
      await migrator.createAll();
      final now = DateTime.now().toUtc();
      await batch(
        (batch) => batch.insertAll(libraryBookmarksTable, [
          for (final builtin in BuiltinBookmark.values)
            LibraryBookmarksTableCompanion.insert(
              id: builtin.id,
              builtinKey: Value(builtin.name),
              argb: builtin.initialArgb,
              iconKey: builtin.initialIcon.name,
              sortOrder: builtin.index,
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
        ]),
      );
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
    native: DriftNativeOptions(
      databaseDirectory: () async {
        final support = await getApplicationSupportDirectory();
        final directory = Directory.fromUri(support.uri.resolve('shinga/database/'));
        await directory.create(recursive: true);
        return directory;
      },
    ),
  );
}
