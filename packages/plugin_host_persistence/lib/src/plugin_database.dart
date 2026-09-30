import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'plugin_database.g.dart';

/// Persistent ordinary settings, physically separate from encrypted secrets.
class PluginSettings extends Table {
  /// Manifest setting ID.
  TextColumn get id => text()();

  /// Canonical JSON value.
  TextColumn get value => text()();

  /// Setting kind at the time of the last save.
  TextColumn get kind => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Ciphertext and nonce for one secret, never plaintext.
class PluginSecrets extends Table {
  /// Manifest secret ID.
  TextColumn get id => text()();

  /// AES-GCM nonce, ciphertext and authentication tag.
  BlobColumn get sealed => blob()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The revision for compare-and-swap settings writes.
class PluginRevisions extends Table {
  /// One fixed revision row.
  IntColumn get id => integer()();

  /// Monotonically increasing settings revision.
  IntColumn get revision => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// One installation's bounded JSON key-value state.
class PluginStorageEntries extends Table {
  /// Storage key.
  TextColumn get key => text()();

  /// Canonical JSON value encoded as UTF-8 text.
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Owns schema and transactions for exactly one installation database file.
@DriftDatabase(tables: [PluginSettings, PluginSecrets, PluginRevisions, PluginStorageEntries])
final class PluginDatabase extends _$PluginDatabase {
  /// Opens one existing or new installation file without destructive fallback.
  PluginDatabase(File file, {QueryInterceptor? interceptor}) : super(_executor(file, interceptor));

  /// Opens an in-memory database for focused persistence tests.
  PluginDatabase.memory() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await customStatement('INSERT INTO plugin_revisions (id, revision) VALUES (1, 0)');
    },
  );
}

QueryExecutor _executor(File file, QueryInterceptor? interceptor) {
  final native = NativeDatabase.createInBackground(file);
  return interceptor == null ? native : native.interceptWith(interceptor);
}
