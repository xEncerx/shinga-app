import 'package:freezed_annotation/freezed_annotation.dart';

part 'library_snapshot_json.freezed.dart';
part 'library_snapshot_json.g.dart';

/// Stored source snapshot; its keys are also consumed by library SQL queries.
@freezed
abstract class LibrarySnapshotJson with _$LibrarySnapshotJson {
  /// Creates a complete stored source projection.
  const factory LibrarySnapshotJson({
    /// Logical plugin identity.
    @JsonKey(name: 'pluginId') required String pluginId,

    /// Source-local title identity.
    @JsonKey(name: 'titleId') required String titleId,

    /// Installation which produced this result.
    @JsonKey(name: 'installationId') required String installationId,

    /// Executed package digest.
    required String digest,

    /// Captured source-settings revision.
    @JsonKey(name: 'settingsRevision') required int settingsRevision,

    /// Captured locale tag.
    required String locale,

    /// Typed field encodings indexed by stable SQL field keys.
    required Map<String, Object?> fields,

    /// Distinguishes an absent cover from a cover with absent URLs.
    @JsonKey(name: 'hasCover') required bool hasCover,

    /// Full-size source image.
    @JsonKey(name: 'coverOriginal') String? coverOriginal,

    /// Thumbnail source image.
    @JsonKey(name: 'coverThumbnail') String? coverThumbnail,

    /// Source view count.
    int? views,

    /// Source favorite count.
    int? favorites,

    /// Source rating.
    double? rating,

    /// Number of source ratings.
    @JsonKey(name: 'scoredBy') int? scoredBy,
  }) = _LibrarySnapshotJson;

  /// Rejects malformed required values at the persistence boundary.
  factory LibrarySnapshotJson.fromJson(Map<String, Object?> json) =>
      _$LibrarySnapshotJsonFromJson(json);
}
