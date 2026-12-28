import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:shinga/core/storage/store_paths.dart';

part 'app_database.g.dart';
part 'package:shinga/features/settings/data/storage/app_settings_dao.dart';
part 'package:shinga/features/search/data/storage/search_history_dao.dart';
part 'package:shinga/features/settings/data/storage/ad_blocker_filter_subscriptions_table.dart';
part 'package:shinga/features/settings/data/storage/app_settings_table.dart';

/// Local settings, subscriptions and search history, independent of the library.
@DriftDatabase(
  tables: [AppSettingsTable, AdBlockerFilterSubscriptionsTable, SearchHistoryTable],
  daos: [AppSettingsDao, SearchHistoryDao],
)
final class AppDatabase extends _$AppDatabase {
  /// Takes ownership of the executor, applying the same guards on every path.
  AppDatabase(super.e);

  /// Opens the preflighted application path in a database isolate.
  factory AppDatabase.open(StorePaths paths) {
    final file = paths.app;
    file.parent.createSync(recursive: true);
    return AppDatabase(NativeDatabase.createBackgroundConnection(file));
  }

  @override
  int get schemaVersion => 1;

  Future<int> _marker() async =>
      (await customSelect('PRAGMA application_id').getSingle()).read<int>('application_id');

  static Future<List<String>> _schema(GeneratedDatabase db) async {
    final rows = await db
        .customSelect("SELECT sql FROM sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY name")
        .get();
    return [for (final row in rows) row.read('sql')];
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => transaction(() async {
      if (await _marker() != 0 ||
          await customSelect('SELECT 1 FROM sqlite_schema LIMIT 1').getSingleOrNull() != null) {
        throw const IncompatibleAppStore();
      }
      await migrator.createAll();
      await customStatement('PRAGMA application_id = ${StorePaths.applicationId}');
      await customStatement('PRAGMA user_version = 1');
    }),
    onUpgrade: (_, _, _) async => throw const IncompatibleAppStore(),
    beforeOpen: (details) async {
      if (await _marker() != StorePaths.applicationId) throw const IncompatibleAppStore();
      if (!details.wasCreated) {
        final template = _SchemaTemplate();
        try {
          if (!listEquals(await _schema(template), await _schema(this))) {
            throw const IncompatibleAppStore();
          }
        } finally {
          await template.close();
        }
      }
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

final class _SchemaTemplate extends _$AppDatabase {
  _SchemaTemplate() : super(NativeDatabase.memory());
  @override
  int get schemaVersion => 1;
}
