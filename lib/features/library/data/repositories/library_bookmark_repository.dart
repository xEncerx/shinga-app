part of 'library_repository_impl.dart';

final class _DriftLibraryBookmarks implements LibraryBookmarks {
  _DriftLibraryBookmarks(
    this._dao,
    this._entries,
    this._changes,
    this._publications,
    this._watches,
  );

  final LibraryBookmarksDao _dao;
  final _DriftLibraryRepository _entries;
  final LibraryChangesDao _changes;
  final _PublicationQueue _publications;
  final _NativeWatchLifetime _watches;

  @override
  Future<List<LibraryBookmark>> getAll() =>
      _publications.run(() async => (await _dao.getAll()).map(LibraryMapper.bookmark).toList());

  @override
  Stream<List<LibraryBookmark>> watch() => _watches.own(
    _dao
        .watchAll()
        .distinct(LibraryMapper.sameBookmarks)
        .map((rows) => rows.map(LibraryMapper.bookmark).toList()),
  );

  @override
  Future<String> create({
    required String name,
    required int argb,
    required BookmarkIcon iconKey,
    required int order,
    PluginCancellationToken? cancellation,
  }) => _publications.commit(() async {
    final id = newLibraryId();
    final now = DateTime.now().toUtc();
    await _dao.insertBookmark(
      LibraryBookmarksTableCompanion.insert(
        id: id,
        nameOverride: Value(name),
        argb: argb,
        iconKey: LibraryBookmarkKeys.icon(iconKey),
        sortOrder: order,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _changes.put(kind: 'bookmark', id: id, revision: 1, now: now);
    return id;
  }, cancellation: cancellation);

  @override
  Future<void> edit(
    String id, {
    required String? name,
    required int argb,
    required BookmarkIcon iconKey,
    PluginCancellationToken? cancellation,
  }) => _publications.commit(() async {
    final now = DateTime.now().toUtc();
    final row = await _dao.edit(
      id,
      LibraryBookmarksTableCompanion(
        nameOverride: Value(name),
        argb: Value(argb),
        iconKey: Value(LibraryBookmarkKeys.icon(iconKey)),
      ),
      now,
    );
    if (row == null) throw LibraryBookmarkMissing(id);
    await _changes.put(kind: 'bookmark', id: id, revision: row.revision, now: now);
  }, cancellation: cancellation);

  @override
  Future<void> reorder(List<String> ids, {PluginCancellationToken? cancellation}) =>
      _publications.commit(() async {
        final current = await _dao.getAll();
        if (ids.length != current.length ||
            ids.toSet().length != ids.length ||
            !ids.toSet().containsAll(current.map((row) => row.id))) {
          throw ArgumentError.value(ids, 'ids', 'Must be the complete bookmark permutation');
        }
        final byId = {for (final row in current) row.id: row};
        final now = DateTime.now().toUtc();
        for (final (order, id) in ids.indexed) {
          if (byId[id]!.sortOrder == order) continue;
          final row = (await _dao.edit(
            id,
            LibraryBookmarksTableCompanion(sortOrder: Value(order)),
            now,
          ))!;
          await _changes.put(kind: 'bookmark', id: id, revision: row.revision, now: now);
        }
      }, cancellation: cancellation);

  @override
  Future<void> remove(String id, {String? reassignTo, PluginCancellationToken? cancellation}) =>
      _publications.commit(() async {
        final bookmark = await _dao.getBookmark(id);
        if (bookmark == null) throw LibraryBookmarkMissing(id);
        if (bookmark.builtinKey != null) throw LibraryBuiltinBookmarkProtected(id);
        if (reassignTo == id) throw LibraryBookmarkReplacementInvalid(id);
        if (reassignTo != null && await _dao.getBookmark(reassignTo) == null) {
          throw LibraryBookmarkReplacementMissing(reassignTo);
        }
        final now = DateTime.now().toUtc();
        await _entries._moveBookmarkMemberships(id, reassignTo, now);
        await _dao.removeBookmark(id);
        await _changes.put(
          kind: 'bookmark',
          id: id,
          revision: bookmark.revision + 1,
          now: now,
          deleted: true,
        );
      }, cancellation: cancellation);
}
