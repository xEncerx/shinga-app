import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/data/database/app_database.dart';
import 'package:shinga/features/library/library.dart';

part 'package:shinga/features/library/data/repositories/library_asset_repository.dart';
part 'package:shinga/features/library/data/repositories/library_bookmark_repository.dart';
part 'package:shinga/features/library/data/repositories/library_entry_repository.dart';

/// Builds app-owned persistence/storage behind operation-oriented application APIs.
///
/// The caller retains database ownership and closes it after application disposal.
Future<LibraryApplication> openLibrary({
  required AppDatabase database,
  required LibrarySources sources,
  required LibraryImageFiles files,
}) async {
  final publications = _PublicationQueue(database);
  final watches = _NativeWatchLifetime();
  final entries = _DriftLibraryRepository(
    database.libraryEntriesDao,
    database.libraryBookmarksDao,
    database.libraryChangesDao,
    publications,
    watches,
  );
  final bookmarks = _DriftLibraryBookmarks(
    database.libraryBookmarksDao,
    entries,
    database.libraryChangesDao,
    publications,
    watches,
  );
  final assets = _LocalLibraryAssets(database.libraryAssetsDao, entries, publications, files);
  try {
    await assets.recover();
  } on Object {
    await publications.close();
    await watches.close();
    rethrow;
  }
  return LibraryApplication(
    repository: entries,
    sources: sources,
    bookmarks: bookmarks,
    edits: entries,
    assets: assets,
    disposeLocal: () async {
      try {
        await assets.collect();
      } finally {
        await publications.close();
        await watches.close();
      }
    },
  );
}

// Filesystem publication/GC must serialize with reference mutations. Provider
// calls stay outside this queue. It is not a second SQL execution interface.
final class _PublicationQueue {
  _PublicationQueue(this.database);

  final AppDatabase database;
  Future<void> _tail = Future.value();
  bool _closed = false;

  Future<T> run<T>(Future<T> Function() work, {PluginCancellationToken? cancellation}) {
    if (_closed) return Future.error(StateError('Library is closed'));
    final result = _tail.then((_) {
      requireLibraryNotCancelled(cancellation);
      return work();
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<T> transaction<T>(Future<T> Function() work, PluginCancellationToken? cancellation) =>
      database.transaction(() async {
        final result = await work();
        requireLibraryNotCancelled(cancellation);
        return result;
      });

  Future<T> commit<T>(Future<T> Function() work, {PluginCancellationToken? cancellation}) =>
      run(() => transaction(work, cancellation), cancellation: cancellation);

  Future<void> close() async {
    _closed = true;
    await _tail;
  }
}

// Only subscription lifetime is coordinated here. All data invalidation and
// committed query execution belong to Drift's native .watch() implementation.
final class _NativeWatchLifetime {
  final Set<Future<void> Function()> _closers = {};
  bool _closed = false;

  Stream<T> own<T>(Stream<T> native) => Stream.multi((events) {
    if (_closed) {
      unawaited(events.close());
      return;
    }
    late StreamSubscription<T> subscription;
    Future<void> close() async {
      _closers.remove(close);
      await subscription.cancel();
      // Disposal owns native cancellation, not downstream done delivery: a
      // paused consumer receives done when resumed without holding shutdown.
      unawaited(events.close());
    }

    subscription = native.listen(
      events.add,
      onError: events.addError,
      onDone: () {
        _closers.remove(close);
        unawaited(events.close());
      },
    );
    _closers.add(close);
    events.onCancel = () async {
      _closers.remove(close);
      await subscription.cancel();
    };
  });

  Future<void> close() async {
    _closed = true;
    await Future.wait(_closers.toList().map((close) => close()));
  }
}
