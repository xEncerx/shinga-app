import 'dart:convert';

import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/features/library/data/library_bookmark_keys.dart';
import 'package:shinga/features/library/data/library_field_codec.dart';
import 'package:shinga/features/library/data/snapshot_codec.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/domain/library_repository.dart';

/// Converts persisted rows without embedding SQL or operation policy in consumers.
abstract final class LibraryMapper {
  /// Restores original/effective metadata and all membership-owned values.
  static LibraryEntry entry(StoredLibraryEntry stored, {LibraryMetadata? metadata}) => LibraryEntry(
    id: stored.entry.id,
    key: LibraryKey(stored.entry.pluginId, stored.entry.titleId),
    metadata: metadata ?? _metadata(stored),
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

  static LibraryMetadata _metadata(StoredLibraryEntry stored) {
    try {
      return LibraryMetadata(
        SnapshotCodec.decode(
          stored.snapshot.id,
          stored.snapshot.payload,
          stored.snapshot.fetchedAt,
        ),
        _overrides(stored.overrides),
      );
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(LibraryStorageFailure(error), stackTrace);
    }
  }

  static final Map<String, LibraryField<Object>> _fieldsByKey = {
    for (final field in LibraryField.values) field.key: field,
  };

  static Map<LibraryField<Object>, LibraryOverride<Object>> _overrides(String encoded) {
    final decoded = jsonDecode(encoded);
    if (decoded is! Map<String, dynamic> || decoded.values.any((value) => value is! String)) {
      throw const FormatException('Invalid library overrides');
    }
    final values = decoded.cast<String, String>();
    final result = <LibraryField<Object>, LibraryOverride<Object>>{};
    for (final entry in values.entries) {
      final field = _fieldsByKey[entry.key];
      if (field == null) throw FormatException('Unknown library field: ${entry.key}');
      final value = jsonDecode(entry.value);
      if (value == null && !field.canClear) {
        throw FormatException('Required library field cleared: ${field.key}');
      }
      result[field] = value == null
          ? const LibraryOverride.clear()
          : LibraryOverride.replace(LibraryFieldCodec.decode(field, value));
    }
    return result;
  }

  /// Projects binding race identity without decoding a provider payload.
  static LibraryBinding binding(LibraryEntryRow row) =>
      LibraryBinding(LibraryKey(row.pluginId, row.titleId), row.bindingRevision);

  /// Maps dictionary values without choosing localized display names.
  static LibraryBookmark bookmark(LibraryBookmarkRow row) {
    try {
      return LibraryBookmark(
        id: row.id,
        builtinKey: row.builtinKey == null
            ? null
            : LibraryBookmarkKeys.parseBuiltin(row.builtinKey!),
        nameOverride: row.nameOverride,
        argb: row.argb,
        iconKey: LibraryBookmarkKeys.parseIcon(row.iconKey),
        order: row.sortOrder,
        revision: row.revision,
      );
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(LibraryStorageFailure(error), stackTrace);
    }
  }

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
