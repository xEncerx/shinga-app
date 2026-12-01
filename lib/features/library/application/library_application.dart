import 'dart:async';

import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/application/library_bookmarks.dart';
import 'package:shinga/features/library/application/library_edits.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/domain/library_repository.dart';
import 'package:shinga/features/library/domain/library_sources.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Orchestrates full source acquisition without holding local publication transactions.
final class LibraryApplication {
  /// Accepts operation-oriented local APIs, not database or filesystem construction.
  LibraryApplication({
    required this._repository,
    required this._sources,
    required this.bookmarks,
    required this.edits,
    required this.assets,
    required this._disposeLocal,
  });

  final LibraryRepository _repository;
  final LibrarySources _sources;
  final Future<void> Function() _disposeLocal;

  /// Persisted dictionary application API.
  final LibraryBookmarks bookmarks;

  /// Atomic field-scoped personal mutations.
  final LibraryEdits edits;

  /// Immutable local image application API.
  final LibraryAssets assets;
  final Set<Future<void>> _work = {};
  Future<void>? _disposal;
  bool _closed = false;

  Future<T> _admit<T>(Future<T> Function() body) {
    if (_closed) return Future.error(StateError('Library is closed'));
    final result = Future<T>.sync(body);
    final settled = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _work.add(settled);
    unawaited(settled.whenComplete(() => _work.remove(settled)));
    return result;
  }

  /// Reads local committed state even when the source is missing or unavailable.
  Future<LibraryEntry?> get(String id) => _admit(() => _repository.get(id));

  /// Reads the complete local library without executing a provider.
  Future<List<LibraryEntry>> getAll() => _admit(_repository.getAll);

  /// Reads bounded local overlays for logical source keys.
  Future<Map<LibraryKey, LibraryRef>> refs(Iterable<LibraryKey> keys) =>
      _admit(() => _repository.refs(keys));

  /// Watches only memberships represented by the current catalog dataset.
  Stream<Map<LibraryKey, String>> watchBookmarkRefs(List<LibraryKey> keys) =>
      _repository.watchBookmarkRefs(keys);

  /// Watches coherent local commits and terminates with the application lifetime.
  Stream<List<LibraryEntry>> watch() => _repository.watch();

  /// Watches one committed title without decoding the rest of the library.
  Stream<LibraryEntry?> watchEntry(String id) => _repository.watchEntry(id);

  /// Watches filtered database pages with coherent loaded/unloaded boundaries.
  Stream<LibraryPage> watchQuery(LibraryQuery query, {int limit = 40}) =>
      _repository.watchQuery(query, limit: limit);

  /// Reads one coherent bounded prefix without creating a query subscription.
  Future<LibraryPage> readQuery(LibraryQuery query, {int limit = 40}) =>
      _admit(() => _repository.readQuery(query, limit: limit));

  /// Observes native invalidation hints independently of cached tab count.
  ///
  /// A rollback may also signal; subsequent reads still return committed state.
  Stream<void> watchInvalidation() => _repository.watchInvalidation();

  Future<LibrarySnapshot> _fetch(LibraryKey key, PluginCancellationToken? cancellation) async {
    requireLibraryNotCancelled(cancellation);
    final result = await _sources.fetch(key, cancellation: cancellation);
    requireLibraryNotCancelled(cancellation);
    switch (result) {
      case SourceSuccess<CatalogTitleDetails>(:final value, :final environment):
        if (value.preview.reference.titleId != key.titleId ||
            value.preview.reference.source != environment.source ||
            environment.source.pluginId != key.pluginId) {
          throw LibrarySourceIdentityMismatch(key, value.preview.reference, environment.source);
        }
        return LibrarySnapshot(
          id: newLibraryId(),
          details: value,
          environment: environment,
          fetchedAt: DateTime.now().toUtc(),
        );
      case SourceFailure<CatalogTitleDetails>(:final reason):
        throw LibrarySourceFailure(key, reason);
      case SourceUnsupported<CatalogTitleDetails>():
        throw LibrarySourceUnsupported(key);
    }
  }

  /// Obtains full details before asking the local repository to publish membership.
  Future<String> add(
    LibraryKey key, {
    required String bookmarkId,
    PluginCancellationToken? cancellation,
  }) => _admit(() async {
    await _repository.requireBookmark(bookmarkId);
    final snapshot = await _fetch(key, cancellation);
    return await _repository.add(key, snapshot, bookmarkId, cancellation: cancellation);
  });

  /// Creates membership or changes only its bookmark when another writer added it.
  Future<String> addOrBookmark(LibraryKey key, {required String bookmarkId}) => _admit(() async {
    final existing = (await _repository.refs([key]))[key];
    if (existing != null) {
      await edits.bookmark(existing.id, bookmarkId);
      return existing.id;
    }
    try {
      return await add(key, bookmarkId: bookmarkId);
    } on LibraryDuplicateEntry {
      final winner = (await _repository.refs([key]))[key];
      if (winner == null) rethrow;
      await edits.bookmark(winner.id, bookmarkId);
      return winner.id;
    }
  });

  /// Refreshes only source data and rejects stale binding generations.
  Future<void> refresh(String id, {PluginCancellationToken? cancellation}) => _admit(() async {
    final binding = await _repository.binding(id);
    final snapshot = await _fetch(binding.key, cancellation);
    await _repository.replaceSource(
      id,
      binding.revision,
      binding.key,
      snapshot,
      cancellation: cancellation,
    );
  });

  /// Transfers without merging or rewriting any personal value or checkpoint URL.
  /// When supplied, [expectedOrigin] must match the binding captured before acquisition.
  Future<void> transfer(
    String id,
    LibraryKey destination, {
    LibraryKey? expectedOrigin,
    PluginCancellationToken? cancellation,
  }) => _admit(() async {
    final binding = await _repository.binding(id);
    if (expectedOrigin != null && binding.key != expectedOrigin) {
      throw LibraryOriginChanged(expectedOrigin, binding.key);
    }
    final snapshot = await _fetch(destination, cancellation);
    await _repository.replaceSource(
      id,
      binding.revision,
      destination,
      snapshot,
      cancellation: cancellation,
    );
  });

  /// Removes membership and its dependent user intent through the atomic local API.
  Future<void> remove(String id, {PluginCancellationToken? cancellation}) =>
      _admit(() => _repository.remove(id, cancellation: cancellation));

  /// Drains admitted source/local work before plugin/database owners may close.
  Future<void> dispose() => _disposal ??= _dispose();
  Future<void> _dispose() async {
    _closed = true;
    await Future.wait(_work.toList());
    await _disposeLocal();
  }
}
