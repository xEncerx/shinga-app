import 'dart:convert';

import 'package:shinga/data/database/app_database.dart';
import 'package:shinga/features/library/data/snapshot_codec.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/domain/library_repository.dart';

/// Converts persisted rows without embedding SQL or operation policy in consumers.
abstract final class LibraryMapper {
  /// Restores original/effective metadata and all membership-owned values.
  static LibraryEntry entry(StoredLibraryEntry stored, {LibraryMetadata? metadata}) => LibraryEntry(
    id: stored.entry.id,
    key: LibraryKey(stored.entry.pluginId, stored.entry.titleId),
    metadata:
        metadata ??
        LibraryMetadata(
          SnapshotCodec.decode(
            stored.snapshot.id,
            stored.snapshot.payload,
            stored.snapshot.fetchedAt,
          ),
          (jsonDecode(stored.overrides) as Map).cast<String, String>(),
        ),
    userState: LibraryUserState(
      bookmarkId: stored.entry.bookmarkId,
      isFavorite: stored.state.favorite,
      rating: stored.state.rating,
      note: stored.state.note,
      chapter: stored.state.chapter,
      volume: stored.state.volume,
      readUrl: stored.state.readUrl,
    ),
    revision: stored.entry.revision,
    createdAt: stored.entry.createdAt.toUtc(),
    updatedAt: stored.entry.updatedAt.toUtc(),
  );

  /// Projects binding race identity without decoding a provider payload.
  static LibraryBinding binding(LibraryEntryRow row) =>
      LibraryBinding(LibraryKey(row.pluginId, row.titleId), row.bindingRevision);

  /// Maps dictionary values without choosing localized display names.
  static LibraryBookmark bookmark(LibraryBookmarkRow row) => LibraryBookmark(
    id: row.id,
    builtinKey: row.builtinKey == null ? null : BuiltinBookmark.values.byName(row.builtinKey!),
    nameOverride: row.nameOverride,
    argb: row.argb,
    iconKey: BookmarkIcon.values.byName(row.iconKey),
    order: row.sortOrder,
    revision: row.revision,
  );

  /// Captures a complete immutable source payload for persistence.
  static LibrarySnapshotsTableCompanion snapshot(LibrarySnapshot snapshot) =>
      LibrarySnapshotsTableCompanion.insert(
        id: snapshot.id,
        payload: SnapshotCodec.encode(snapshot),
        fetchedAt: snapshot.fetchedAt,
      );

  /// Filters native invalidations that do not change any projected persisted value.
  static bool sameEntries(List<StoredLibraryEntry> left, List<StoredLibraryEntry> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i].entry != right[i].entry ||
          left[i].snapshot != right[i].snapshot ||
          left[i].state != right[i].state ||
          left[i].overrides != right[i].overrides) {
        return false;
      }
    }
    return true;
  }

  /// Avoids re-emitting identical dictionary reads after unrelated invalidations.
  static bool sameBookmarks(List<LibraryBookmarkRow> left, List<LibraryBookmarkRow> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }
}
