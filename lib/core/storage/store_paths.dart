import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// The existing database cannot be used by the split application stores.
final class IncompatibleAppStore implements Exception {
  /// Requires explicit intervention; no files have been replaced.
  const IncompatibleAppStore();
}

/// Application-support locations available after the app database preflight.
final class StorePaths {
  StorePaths._(this._root);

  /// SQLite application ID reserved for the app-only schema.
  static const int applicationId = 0x53484150;

  final Uri _root;

  /// Settings, search history and ad-block subscriptions.
  File get app => File.fromUri(_root.resolve('database/shinga.sqlite'));

  /// Exclusive root for the offline database and immutable objects.
  Directory get library => Directory.fromUri(_root.resolve('library/'));

  /// Operational state excluded from backup independently of app settings.
  Directory get cloud => Directory.fromUri(_root.resolve('cloud/'));

  /// Checks the existing file read-only before creating or recovering any store.
  ///
  /// Throws [IncompatibleAppStore] for another schema, including the combined
  /// database. File and SQLite failures propagate and must also stop opening.
  static StorePaths inspect(Directory support) {
    final paths = StorePaths._(support.absolute.uri.resolve('shinga/'));
    final path = paths.app.path;
    if (FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.notFound) {
      return paths;
    }
    final database = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      final tables = database.select(
        "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
      );
      const expected = {'app_settings', 'search_history_table', 'ad_blocker_filter_subscriptions'};
      final marker = database.select('PRAGMA application_id').single.values.single;
      if (marker == 0 &&
          database.userVersion == 0 &&
          database.select('SELECT 1 FROM sqlite_schema LIMIT 1').isEmpty) {
        return paths;
      }
      if (database.userVersion != 1 ||
          marker != applicationId ||
          tables.length != expected.length ||
          !tables.every((row) => expected.contains(row['name']))) {
        throw const IncompatibleAppStore();
      }
      return paths;
    } finally {
      database.close();
    }
  }
}
