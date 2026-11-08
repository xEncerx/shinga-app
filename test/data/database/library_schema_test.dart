import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/data/database/app_database.dart';
import 'package:shinga/features/library/domain/library_models.dart';

Future<List<String>> _schemaSql() async {
  final schema = (jsonDecode(
    await File('drift_schemas/app_database/drift_schema_v1.json').readAsString(),
  ) as Map).cast<String, Object?>();
  return [
    for (final entity in schema['fixed_sql']! as List)
      for (final statement in ((entity as Map)['sql'] as List)) (statement as Map)['sql'] as String,
  ];
}

enum _FailurePoint { schemaObject, partialSeed, afterInitializationCommit }

final class _OpeningFault extends QueryInterceptor {
  _OpeningFault(this.point);
  final _FailurePoint point;
  bool reached = false;
  int? objectsAtFailure;
  int? seedsAtFailure;
  int? versionAtFailure;
  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_OpeningUser(user, this));
  Future<void> _interrupt(QueryExecutor executor) async {
    reached = true;
    objectsAtFailure =
        (await executor.runSelect(
              "SELECT COUNT(*) AS n FROM sqlite_master WHERE name LIKE 'library_%'",
              const [],
            )).single['n']!
            as int;
    seedsAtFailure =
        (await executor.runSelect(
              'SELECT COUNT(*) AS n FROM library_bookmarks',
              const [],
            )).single['n']!
            as int;
    versionAtFailure =
        (await executor.runSelect('PRAGMA user_version', const [])).single['user_version']! as int;
    throw StateError('Interrupted fresh initialization at ${point.name}');
  }

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) async {
    await executor.runCustom(statement, args);
    if (!reached &&
        ((point == _FailurePoint.schemaObject &&
                statement.startsWith('CREATE TRIGGER') &&
                statement.contains('library_')) ||
            (point == _FailurePoint.afterInitializationCommit &&
                statement == 'PRAGMA foreign_keys = ON'))) {
      await _interrupt(executor);
    }
  }

  @override
  Future<void> runBatched(QueryExecutor executor, BatchedStatements statements) async {
    if (!reached &&
        point == _FailurePoint.partialSeed &&
        statements.statements.any((sql) => sql.contains('library_bookmarks'))) {
      // Execute an actual prefix of the production batch inside its actual
      // transaction, then fail as a native batch interrupted after two rows.
      await executor.runBatched(
        BatchedStatements(statements.statements, statements.arguments.take(2).toList()),
      );
      await _interrupt(executor);
    } else {
      await executor.runBatched(statements);
    }
  }
}

final class _OpeningUser implements QueryExecutorUser {
  _OpeningUser(this.user, this.interceptor);
  final QueryExecutorUser user;
  final QueryInterceptor interceptor;
  @override
  int get schemaVersion => user.schemaVersion;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) =>
      user.beforeOpen(executor.interceptWith(interceptor), details);
}

Future<Map<String, Object?>> _structure(AppDatabase database) async {
  final result = <String, Object?>{};
  for (final entity
      in await database
          .customSelect(
            "SELECT name,type FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name",
          )
          .get()) {
    final name = entity.read<String>('name');
    final type = entity.read<String>('type');
    if (type != 'table') {
      result[name] = type;
      continue;
    }
    final foreignKeys =
        (await database.customSelect('PRAGMA foreign_key_list("$name")').get())
            .map(
              (row) => Map<String, Object?>.from(row.data)
                ..remove('id')
                ..remove('seq'),
            )
            .toList()
          ..sort((a, b) => '${a['table']}:${a['from']}'.compareTo('${b['table']}:${b['from']}'));
    final indexes = <String, Object?>{};
    for (final index in await database.customSelect('PRAGMA index_list("$name")').get()) {
      final indexName = index.read<String>('name');
      indexes[indexName] = {
        'unique': index.read<int>('unique'),
        'columns': (await database.customSelect('PRAGMA index_info("$indexName")').get())
            .map((row) => row.data)
            .toList(),
      };
    }
    result[name] = {
      'columns': (await database.customSelect('PRAGMA table_info("$name")').get())
          .map((row) => row.data)
          .toList(),
      'foreignKeys': foreignKeys,
      'indexes': indexes,
    };
  }
  return result;
}

Future<void> _checkConstraints(AppDatabase db) async {
  final now = DateTime.now().toUtc();
  await db
      .into(db.libraryBookmarksTable)
      .insertOnConflictUpdate(
        LibraryBookmarksTableCompanion.insert(
          id: BuiltinBookmark.reading.id,
          builtinKey: const Value('reading'),
          argb: 0,
          iconKey: 'book',
          sortOrder: 0,
          revision: 1,
          createdAt: now,
          updatedAt: now,
        ),
      );
  for (final icon in BookmarkIcon.values) {
    await db.customStatement(
      'UPDATE library_bookmarks SET icon_key=? WHERE id=?',
      [icon.name, BuiltinBookmark.reading.id],
    );
    final saved = await (db.select(
      db.libraryBookmarksTable,
    )..where((row) => row.id.equals(BuiltinBookmark.reading.id))).getSingle();
    expect(saved.iconKey, icon.name);
  }
  await db
      .into(db.librarySnapshotsTable)
      .insert(LibrarySnapshotsTableCompanion.insert(id: 'snapshot', payload: '{}', fetchedAt: now));
  final entry = LibraryEntriesTableCompanion.insert(
    id: 'entry',
    pluginId: 'provider',
    titleId: 'title',
    snapshotId: 'snapshot',
    bookmarkId: BuiltinBookmark.reading.id,
    revision: 1,
    createdAt: now,
    updatedAt: now,
  );
  await db.into(db.libraryEntriesTable).insert(entry);
  await db
      .into(db.libraryUserStateTable)
      .insert(LibraryUserStateTableCompanion.insert(entryId: 'entry'));
  await expectLater(
    db.into(db.libraryEntriesTable).insert(entry.copyWith(id: const Value('duplicate'))),
    throwsException,
  );
  for (final sql in [
    "UPDATE library_entries SET bookmark_id=NULL WHERE id='entry'",
    "UPDATE library_entries SET bookmark_id='absent' WHERE id='entry'",
    "UPDATE library_user_state SET rating=1.5 WHERE entry_id='entry'",
    "UPDATE library_user_state SET rating=11 WHERE entry_id='entry'",
    "INSERT INTO library_user_state(entry_id) VALUES('absent')",
    "INSERT INTO library_overrides(entry_id,field,value) VALUES('entry','cover','{}')",
    "INSERT INTO library_overrides(entry_id,field,value) VALUES('entry','title','null')",
    "INSERT INTO library_overrides(entry_id,field,value) VALUES('entry','views','12')",
    "UPDATE library_bookmarks SET icon_key='unknown' WHERE builtin_key='reading'",
    "DELETE FROM library_bookmarks WHERE builtin_key='reading'",
    "UPDATE library_bookmarks SET id='changed' WHERE builtin_key='reading'",
  ]) {
    await expectLater(db.customStatement(sql), throwsException);
  }
  await db.customStatement("UPDATE library_user_state SET rating=NULL WHERE entry_id='entry'");
  expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
}

/// Proves the complete fresh baseline and non-destructive unsupported opening.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('fresh baseline export agrees with typed schema and actual constraints', () async {
    final actual = AppDatabase(NativeDatabase.memory());
    late Map<String, Object?> structure;
    try {
      expect(actual.schemaVersion, 1);
      structure = await _structure(actual);
      expect(
        (await actual.customSelect('SELECT COUNT(*) AS n FROM library_bookmarks').getSingle())
            .read<int>('n'),
        4,
      );
      await _checkConstraints(actual);
    } finally {
      await actual.close();
    }
    final sql = await _schemaSql();
    final exported = AppDatabase(
      NativeDatabase.memory(
        setup: (db) {
          sql.forEach(db.execute);
          db.userVersion = 1;
        },
      ),
    );
    try {
      expect(await _structure(exported), structure);
      await _checkConstraints(exported);
    } finally {
      await exported.close();
    }
  });
  for (final point in _FailurePoint.values) {
    test('fresh initialization failure/reopen at ${point.name}', () async {
      final directory = await Directory.systemTemp.createTemp('library-open-fault-');
      final file = File('${directory.path}/app.sqlite');
      final fault = _OpeningFault(point);
      var database = AppDatabase(NativeDatabase(file).interceptWith(fault));
      try {
        await expectLater(database.customSelect('SELECT 1').get(), throwsStateError);
        expect(fault.reached, isTrue);
        expect(fault.objectsAtFailure, greaterThanOrEqualTo(2));
        expect(fault.seedsAtFailure, switch (point) {
          _FailurePoint.schemaObject => 0,
          _FailurePoint.partialSeed => 2,
          _FailurePoint.afterInitializationCommit => 4,
        });
        expect(fault.versionAtFailure, point == _FailurePoint.afterInitializationCommit ? 1 : 0);
      } finally {
        await database.close();
      }
      var inspected = false;
      database = AppDatabase(
        NativeDatabase(
          file,
          setup: (db) {
            inspected = true;
            final committed = point == _FailurePoint.afterInitializationCommit;
            expect(db.userVersion, committed ? 1 : 0);
            expect(
              db
                  .select("SELECT COUNT(*) AS n FROM sqlite_master WHERE name LIKE 'library_%'")
                  .single['n'],
              committed ? greaterThan(0) : 0,
            );
            if (committed) {
              expect(db.select('SELECT COUNT(*) AS n FROM library_bookmarks').single['n'], 4);
            }
          },
        ),
      );
      try {
        expect(
          (await database.customSelect('SELECT COUNT(*) AS n FROM library_bookmarks').getSingle())
              .read<int>('n'),
          4,
        );
        expect(inspected, isTrue);
        expect(
          (await database.customSelect('PRAGMA user_version').getSingle()).read<int>(
            'user_version',
          ),
          1,
        );
        expect(await database.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      } finally {
        await database.close();
        await directory.delete(recursive: true);
      }
    });
  }
  test('unsupported schema fails without deleting data or changing its version', () async {
    final directory = await Directory.systemTemp.createTemp('library-unsupported-');
    final file = File('${directory.path}/app.sqlite');
    var database = AppDatabase(
      NativeDatabase(
        file,
        setup: (db) {
          db
            ..execute('CREATE TABLE sentinel(value TEXT NOT NULL)')
            ..execute("INSERT INTO sentinel VALUES('must survive')")
            ..userVersion = 2;
        },
      ),
    );
    await expectLater(database.customSelect('SELECT 1').get(), throwsStateError);
    await database.close();
    var preserved = false;
    database = AppDatabase(
      NativeDatabase(
        file,
        setup: (db) {
          preserved =
              db.userVersion == 2 &&
              db.select('SELECT value FROM sentinel').single['value'] == 'must survive';
        },
      ),
    );
    await expectLater(database.customSelect('SELECT 1').get(), throwsStateError);
    expect(preserved, isTrue);
    await database.close();
    await directory.delete(recursive: true);
  });
}
