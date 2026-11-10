part of 'library_repository_impl.dart';

final class _DriftLibraryRepository implements LibraryRepository, LibraryEdits {
  _DriftLibraryRepository(
    this._entries,
    this._bookmarks,
    this._changes,
    this._publications,
    this._watches,
  );

  final LibraryEntriesDao _entries;
  final LibraryBookmarksDao _bookmarks;
  final LibraryChangesDao _changes;
  final _PublicationQueue _publications;
  final _NativeWatchLifetime _watches;

  @override
  Future<LibraryEntry?> get(String id) => _publications.run(() async {
    final stored = await _entries.getEntry(id);
    return stored == null ? null : LibraryMapper.entry(stored);
  });

  @override
  Future<List<LibraryEntry>> getAll() =>
      _publications.run(() async => (await _entries.getAll()).map(LibraryMapper.entry).toList());

  @override
  Stream<List<LibraryEntry>> watch() => _watches.own(
    _entries
        .watchAll()
        .distinct(LibraryMapper.sameEntries)
        .map((rows) => rows.map(LibraryMapper.entry).toList()),
  );

  @override
  Stream<LibraryEntry?> watchEntry(String id) {
    StoredLibraryEntry? previous;
    LibraryEntry? projected;
    return _watches.own(
      _entries.watchEntry(id).map((stored) {
        if (stored == null) {
          previous = null;
          projected = null;
          return null;
        }
        final old = previous;
        if (old != null &&
            old.entry == stored.entry &&
            old.snapshot == stored.snapshot &&
            old.state == stored.state &&
            old.overrides == stored.overrides) {
          return projected;
        }
        final metadata = old?.snapshot == stored.snapshot && old?.overrides == stored.overrides
            ? projected?.metadata
            : null;
        previous = stored;
        return projected = LibraryMapper.entry(stored, metadata: metadata);
      }).distinct(),
    );
  }

  @override
  Stream<LibraryPage> watchQuery(LibraryQuery query, {required int limit}) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    return _watches.own(
      _entries
          .watchQuery(query, limit: limit + 1)
          .map(
            (rows) => LibraryPage(
              rows.take(limit).map(LibraryMapper.entry).toList(),
              hasMore: rows.length > limit,
            ),
          ),
    );
  }

  @override
  Future<LibraryPage> readQuery(LibraryQuery query, {required int limit}) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    return _publications.run(() async {
      final rows = await _entries.readQuery(query, limit: limit + 1);
      return LibraryPage(
        rows.take(limit).map(LibraryMapper.entry).toList(),
        hasMore: rows.length > limit,
      );
    });
  }

  @override
  Stream<void> watchInvalidation() => _watches.own(_entries.watchInvalidation());

  @override
  Future<Map<LibraryKey, LibraryRef>> refs(Iterable<LibraryKey> keys) =>
      _publications.run(() async {
        final distinct = keys.toSet().toList();
        final result = <LibraryKey, LibraryRef>{};
        for (var start = 0; start < distinct.length; start += 400) {
          final rows = await _entries.getByKeys(distinct.skip(start).take(400).toList());
          for (final row in rows) {
            final entry = LibraryMapper.entry(row);
            result[entry.key] = entry;
          }
        }
        return result;
      });

  @override
  Stream<Map<LibraryKey, String>> watchBookmarkRefs(List<LibraryKey> keys) => _watches.own(
    _entries.watchBookmarkRefs(keys.toSet().toList()),
  );

  Future<LibraryEntryRow> _requireEntry(String id) async {
    final row = await _entries.membership(id);
    if (row == null) throw LibraryEntryMissing(id);
    return row;
  }

  Future<void> _requireBookmark(String id) async {
    if (await _bookmarks.getBookmark(id) == null) throw LibraryBookmarkMissing(id);
  }

  @override
  Future<void> requireBookmark(String bookmarkId) =>
      _publications.run(() => _requireBookmark(bookmarkId));

  @override
  Future<LibraryBinding> binding(String id) =>
      _publications.run(() async => LibraryMapper.binding(await _requireEntry(id)));

  @override
  Future<String> add(
    LibraryKey key,
    LibrarySnapshot snapshot,
    String bookmarkId, {
    PluginCancellationToken? cancellation,
  }) => _publications.commit(() async {
    await _requireBookmark(bookmarkId);
    if (await _entries.byKey(key) != null) throw LibraryDuplicateEntry(key);
    final id = newLibraryId();
    final now = DateTime.now().toUtc();
    await _entries.insertSnapshot(LibraryMapper.snapshot(snapshot));
    await _entries.insertMembership(
      LibraryEntriesTableCompanion.insert(
        id: id,
        pluginId: key.pluginId,
        titleId: key.titleId,
        snapshotId: snapshot.id,
        bookmarkId: bookmarkId,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _changes.put(kind: 'entry', id: id, revision: 1, now: now);
    return id;
  }, cancellation: cancellation);

  Future<int> _touch(String id) async {
    final now = DateTime.now().toUtc();
    final row = await _entries.touch(id, now);
    if (row == null) throw LibraryEntryMissing(id);
    await _changes.put(kind: 'entry', id: id, revision: row.revision, now: now);
    return row.revision;
  }

  Future<void> _collectSnapshots() => _entries.collectSnapshots();

  Future<void> _moveBookmarkMemberships(String from, String? to, DateTime now) async {
    final affected = await _entries.inBookmark(from);
    if (affected.isEmpty) return;
    if (to == null) throw LibraryBookmarkReplacementRequired(from);
    await _entries.reassignBookmark(from, to, now);
    await _changes.putAll([
      for (final entry in affected)
        LibraryChangesTableCompanion.insert(
          entityKind: 'entry',
          entityId: entry.id,
          revision: entry.revision + 1,
          deleted: false,
          updatedAt: now,
        ),
    ]);
  }

  @override
  Future<void> replaceSource(
    String id,
    int expectedBinding,
    LibraryKey destination,
    LibrarySnapshot snapshot, {
    PluginCancellationToken? cancellation,
  }) => _publications.commit(() async {
    final current = await _requireEntry(id);
    if (current.bindingRevision != expectedBinding) {
      throw LibraryBindingChanged(id, expectedBinding, current.bindingRevision);
    }
    final occupied = await _entries.byKey(destination);
    if (occupied != null && occupied.id != id) {
      throw LibraryTargetOccupied(destination);
    }
    await _entries.insertSnapshot(LibraryMapper.snapshot(snapshot));
    await _entries.updateMembership(
      id,
      LibraryEntriesTableCompanion(
        pluginId: Value(destination.pluginId),
        titleId: Value(destination.titleId),
        snapshotId: Value(snapshot.id),
        bindingRevision: Value(current.bindingRevision + 1),
      ),
    );
    await _touch(id);
    await _entries.collectSnapshots();
  }, cancellation: cancellation);

  @override
  Future<void> remove(String id, {PluginCancellationToken? cancellation}) =>
      _publications.commit(() async {
        final row = await _requireEntry(id);
        await _entries.removeMembership(id);
        await _changes.put(
          kind: 'entry',
          id: id,
          revision: row.revision + 1,
          now: DateTime.now().toUtc(),
          deleted: true,
        );
        await _entries.collectSnapshots();
      }, cancellation: cancellation);

  @override
  Future<void> metadata<T>(
    String id,
    LibraryField<T> field,
    LibraryOverride<T> edit, {
    PluginCancellationToken? cancellation,
  }) => _publications.commit(() => _writeMetadata(id, field, edit), cancellation: cancellation);
  Future<void> _writeMetadata<T>(String id, LibraryField<T> field, LibraryOverride<T> edit) async {
    await _requireEntry(id);
    if (!LibraryField.values.contains(field)) throw ArgumentError.value(field, 'field');
    if (!edit.isInherited && edit.value == null && !field.canClear) {
      throw LibraryFieldRequired(field);
    }
    if (edit.isInherited) {
      await _entries.removeOverride(id, field.key);
    } else {
      final value = edit.value;
      if (value is SourceLibraryCover) throw const LibraryCoverMustInherit();
      if ((field == LibraryField.chapterCount || field == LibraryField.volumeCount) &&
          value != null &&
          (value as int) < 0) {
        throw LibraryCountInvalid(field, value as int);
      }
      await _entries.putOverride(
        LibraryOverridesTableCompanion.insert(
          entryId: id,
          field: field.key,
          value: jsonEncode(value == null ? null : LibraryFieldCodec.encode(field, value)),
          assetId: Value(value is AssetLibraryCover ? value.assetId : null),
        ),
      );
    }
    await _touch(id);
  }

  Future<int> _personal(
    String id,
    LibraryUserStateTableCompanion patch,
    PluginCancellationToken? cancellation,
  ) => _publications.commit(() async {
    await _requireEntry(id);
    await _entries.updateState(id, patch);
    return await _touch(id);
  }, cancellation: cancellation);

  @override
  Future<void> favorite(String id, bool value, {PluginCancellationToken? cancellation}) =>
      _personal(id, LibraryUserStateTableCompanion(favorite: Value(value)), cancellation);

  @override
  Future<int> rating(String id, int? value, {PluginCancellationToken? cancellation}) async {
    if (value != null && (value < 1 || value > 10)) throw LibraryRatingInvalid(value);
    return await _personal(id, LibraryUserStateTableCompanion(rating: Value(value)), cancellation);
  }

  @override
  Future<void> note(String id, String value, {PluginCancellationToken? cancellation}) =>
      _personal(id, LibraryUserStateTableCompanion(note: Value(value)), cancellation);

  @override
  Future<void> chapter(String id, String value, {PluginCancellationToken? cancellation}) =>
      _personal(id, LibraryUserStateTableCompanion(chapter: Value(value)), cancellation);

  @override
  Future<void> volume(String id, String value, {PluginCancellationToken? cancellation}) =>
      _personal(id, LibraryUserStateTableCompanion(volume: Value(value)), cancellation);

  @override
  Future<void> checkpoint(
    String id, {
    required String chapter,
    required String volume,
    PluginCancellationToken? cancellation,
  }) => _personal(
    id,
    LibraryUserStateTableCompanion(chapter: Value(chapter), volume: Value(volume)),
    cancellation,
  );

  @override
  Future<void> readUrl(String id, String? value, {PluginCancellationToken? cancellation}) =>
      _personal(id, LibraryUserStateTableCompanion(readUrl: Value(value)), cancellation);

  @override
  Future<void> bookmark(String id, String bookmarkId, {PluginCancellationToken? cancellation}) =>
      _publications.commit(() async {
        await _requireEntry(id);
        await _requireBookmark(bookmarkId);
        await _entries.updateMembership(
          id,
          LibraryEntriesTableCompanion(bookmarkId: Value(bookmarkId)),
        );
        await _touch(id);
      }, cancellation: cancellation);
}
