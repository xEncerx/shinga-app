part of 'package:shinga/features/library/data/repositories/library_repository_impl.dart';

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
        iconKey: iconKey.name,
        sortOrder: order,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _changes.put(kind: 'bookmark', id: id, revision: 1, now: now);
    return id;
  }, cancellation: cancellation);

  Future<void> _edit(
    String id,
    LibraryBookmarksTableCompanion patch,
    PluginCancellationToken? cancellation,
  ) => _publications.commit(() async {
    final now = DateTime.now().toUtc();
    final row = await _dao.edit(id, patch, now);
    if (row == null) throw LibraryBookmarkMissing(id);
    await _changes.put(kind: 'bookmark', id: id, revision: row.revision, now: now);
  }, cancellation: cancellation);

  @override
  Future<void> rename(String id, String? name, {PluginCancellationToken? cancellation}) =>
      _edit(id, LibraryBookmarksTableCompanion(nameOverride: Value(name)), cancellation);

  @override
  Future<void> color(String id, int argb, {PluginCancellationToken? cancellation}) =>
      _edit(id, LibraryBookmarksTableCompanion(argb: Value(argb)), cancellation);

  @override
  Future<void> icon(String id, BookmarkIcon value, {PluginCancellationToken? cancellation}) =>
      _edit(id, LibraryBookmarksTableCompanion(iconKey: Value(value.name)), cancellation);

  @override
  Future<void> reorder(String id, int order, {PluginCancellationToken? cancellation}) =>
      _edit(id, LibraryBookmarksTableCompanion(sortOrder: Value(order)), cancellation);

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
