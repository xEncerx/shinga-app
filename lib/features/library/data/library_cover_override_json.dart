import 'package:freezed_annotation/freezed_annotation.dart';

part 'library_cover_override_json.freezed.dart';
part 'library_cover_override_json.g.dart';

/// Stored custom-cover representation, including the SQL-indexed asset identity.
@freezed
abstract class LibraryCoverOverrideJson with _$LibraryCoverOverrideJson {
  /// Creates an encoded cover alternative.
  const factory LibraryCoverOverrideJson({
    /// Stable alternative key.
    required String kind,

    /// User-selected remote URL, when applicable.
    String? url,

    /// Published local asset identity, when applicable.
    @JsonKey(name: 'assetId') String? assetId,
  }) = _LibraryCoverOverrideJson;

  /// Reads a stored cover representation.
  factory LibraryCoverOverrideJson.fromJson(Map<String, Object?> json) =>
      _$LibraryCoverOverrideJsonFromJson(json);
}
