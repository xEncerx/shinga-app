import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

part 'package:shinga/features/library/domain/library_errors.dart';

/// Creates application-owned UUIDs without coupling identity to a source.
String newLibraryId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// A durable logical identity, deliberately independent of installation handles.
@immutable
final class LibraryKey {
  /// Identifies one title in one logical source.
  const LibraryKey(this.pluginId, this.titleId);

  /// Manifest identity used to resolve the current installation on each call.
  final String pluginId;

  /// Provider-local title identity.
  final String titleId;

  @override
  bool operator ==(Object other) =>
      other is LibraryKey && pluginId == other.pluginId && titleId == other.titleId;

  @override
  int get hashCode => Object.hash(pluginId, titleId);
}

/// Stable persisted icon identities, not Flutter font code points.
// TODO: Add more user-selectable and custom bookmark icons.
enum BookmarkIcon {
  /// An open book.
  book,

  /// A completion mark.
  check,

  /// A dropped title.
  brokenHeart,

  /// A planned title.
  clock,
}

/// The four nondeletable, locally named bookmark identities.
enum BuiltinBookmark {
  /// Currently reading.
  reading,

  /// Finished reading.
  completed,

  /// Stopped reading.
  dropped,

  /// Intending to read.
  planning;

  /// Stable UUID, also used for deterministic database seeding.
  String get id => '00000000-0000-4000-8000-00000000000${index + 1}';

  /// Initial icon; subsequent presentation belongs to the persisted bookmark.
  BookmarkIcon get initialIcon => BookmarkIcon.values[index];

  /// Initial ARGB color, editable just like a custom bookmark.
  int get initialArgb => const [0xff2196f3, 0xff4caf50, 0xffef5350, 0xffffa726][index];
}

/// A persisted bookmark; custom names are retained verbatim.
final class LibraryBookmark {
  /// Creates a read projection of the bookmark dictionary.
  const LibraryBookmark({
    required this.id,
    required this.builtinKey,
    required this.nameOverride,
    required this.argb,
    required this.iconKey,
    required this.order,
    required this.revision,
  });

  /// Stable UUID.
  final String id;

  /// Null for user-created bookmarks.
  final BuiltinBookmark? builtinKey;

  /// Custom name or optional builtin name replacement.
  final String? nameOverride;

  /// Persisted unsigned ARGB.
  final int argb;

  /// Supported application icon identity.
  final BookmarkIcon iconKey;

  /// User-controlled ordering.
  final int order;

  /// Monotonic local revision.
  final int revision;
}

/// Effective source/URL/asset cover values, with no device-local paths.
sealed class LibraryCover {
  /// Creates a portable cover value.
  const LibraryCover();

  /// Portable value with no device path.
  Map<String, Object?> toJson();

  /// Restores a supported cover alternative.
  static LibraryCover fromJson(Object? value) {
    final map = (value! as Map).cast<String, Object?>();
    return switch (map['kind']) {
      'url' => UrlLibraryCover(Uri.parse(map['url']! as String)),
      'asset' => AssetLibraryCover(map['assetId']! as String),
      _ => throw const FormatException('Unknown cover alternative'),
    };
  }
}

/// The latest inherited provider cover, retaining both remote image URLs.
final class SourceLibraryCover extends LibraryCover {
  /// Projects source provenance rather than disguising it as a custom URL.
  const SourceLibraryCover(this.cover);

  /// Original provider cover, also retained unchanged on the snapshot.
  final CatalogCover cover;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'source',
    'originalUrl': cover.originalUrl?.toString(),
    'thumbnailUrl': cover.thumbnailUrl?.toString(),
  };
}

/// A user-selected remote image; offline caching is not promised.
final class UrlLibraryCover extends LibraryCover {
  /// Requires an absolute HTTP(S) URL.
  UrlLibraryCover(this.url) {
    if (!url.hasAuthority || !const ['http', 'https'].contains(url.scheme)) {
      throw ArgumentError.value(url, 'url');
    }
  }

  /// Remote image location.
  final Uri url;
  @override
  Map<String, Object?> toJson() => {'kind': 'url', 'url': url.toString()};
}

/// An immutable app-owned file addressed by portable identity.
final class AssetLibraryCover extends LibraryCover {
  /// Refers to a published asset, never a picker path.
  const AssetLibraryCover(this.assetId);

  /// Stable identity resolved locally through the asset API.
  final String assetId;
  @override
  Map<String, Object?> toJson() => {'kind': 'asset', 'assetId': assetId};
}

/// Tri-state metadata edit: inherit, explicit clear, or replacement.
final class LibraryOverride<T> {
  /// Restores the latest snapshot value.
  const LibraryOverride.inherit() : isInherited = true, value = null;

  /// Explicitly clears an optional field.
  const LibraryOverride.clear() : isInherited = false, value = null;

  /// Replaces a field, including an intentionally empty collection.
  const LibraryOverride.replace(T this.value) : isInherited = false;

  /// Whether no user value is persisted.
  final bool isInherited;

  /// Null means explicit clear when not inherited.
  final T? value;
}

Map<String, Object?> _textJson(LocalizedText value) => {
  for (final e in value.values.entries) e.key.value: e.value,
};

LocalizedText _text(Object? value) => LocalizedText({
  for (final e in (value! as Map).entries) LocaleTag.tryParse(e.key as String)!: e.value as String,
});

/// A typed editable field, owning its sole wire codec and source projection.
final class LibraryField<T> {
  const LibraryField._(this.key, this._source, this._encode, this._decode, {this.canClear = true});

  /// Stable persisted field identity.
  final String key;

  /// Whether explicit clear is meaningful for this field.
  final bool canClear;
  final T? Function(CatalogTitleDetails) _source;
  final Object? Function(T) _encode;
  final T Function(Object?) _decode;

  /// Gets the unmodified provider value.
  T? sourceValue(CatalogTitleDetails details) => _source(details);

  /// Encodes a replacement using the same policy as projection reads.
  Object? encode(T value) => _encode(value);

  /// Decodes an owned immutable replacement.
  T decode(Object? value) => _decode(value);

  /// Localized title; unlike optional metadata it cannot be explicitly cleared.
  static final title = LibraryField<LocalizedText>._(
    'title',
    (v) => v.preview.title,
    _textJson,
    _text,
    canClear: false,
  );

  /// Alternative names retain locale and empty-list distinctions.
  static final alternativeTitles = LibraryField<Map<LocaleTag, List<String>>>._(
    'alternativeTitles',
    (v) => v.altNames,
    (v) => {for (final e in v.entries) e.key.value: e.value},
    (v) => Map<LocaleTag, List<String>>.unmodifiable({
      for (final e in (v! as Map).entries)
        LocaleTag.tryParse(e.key as String): List<String>.unmodifiable(e.value as List),
    }),
  );

  /// Localized description.
  static final description = LibraryField<LocalizedText>._(
    'description',
    (v) => v.description,
    _textJson,
    _text,
  );

  /// Effective cover provenance; inherit retains both source URLs.
  static final cover = LibraryField<LibraryCover>._(
    'cover',
    (v) => v.preview.cover == null ? null : SourceLibraryCover(v.preview.cover!),
    (v) => v.toJson(),
    LibraryCover.fromJson,
  );

  /// Ordered authors.
  static final authors = LibraryField<List<String>>._(
    'authors',
    (v) => v.authors,
    (v) => v,
    (v) => List<String>.unmodifiable(v! as List),
  );

  /// Ordered localized genres.
  static final genres = LibraryField<List<LocalizedText>>._(
    'genres',
    (v) => v.genres,
    (v) => v.map(_textJson).toList(),
    (v) => List<LocalizedText>.unmodifiable((v! as List).map(_text)),
  );

  /// Ordered localized categories.
  static final categories = LibraryField<List<LocalizedText>>._(
    'categories',
    (v) => v.categories,
    (v) => v.map(_textJson).toList(),
    (v) => List<LocalizedText>.unmodifiable((v! as List).map(_text)),
  );

  /// Localized type.
  static final type = LibraryField<LocalizedText>._('type', (v) => v.type, _textJson, _text);

  /// Localized publication status.
  static final publicationStatus = LibraryField<LocalizedText>._(
    'publicationStatus',
    (v) => v.preview.status,
    _textJson,
    _text,
  );

  /// Publication start, normalized to UTC.
  static final publicationStart = LibraryField<DateTime>._(
    'publicationStart',
    (v) => v.releasedAt,
    (v) => v.toUtc().toIso8601String(),
    (v) => DateTime.parse(v! as String).toUtc(),
  );

  /// Publication end, normalized to UTC.
  static final publicationEnd = LibraryField<DateTime>._(
    'publicationEnd',
    (v) => v.endedAt,
    (v) => v.toUtc().toIso8601String(),
    (v) => DateTime.parse(v! as String).toUtc(),
  );

  /// Chapter count, independent of the string manual checkpoint.
  static final chapterCount = LibraryField<int>._(
    'chapterCount',
    (v) => v.chapters,
    (v) => v,
    (v) => v! as int,
  );

  /// Volume count, independent of the string manual checkpoint.
  static final volumeCount = LibraryField<int>._(
    'volumeCount',
    (v) => v.volumes,
    (v) => v,
    (v) => v! as int,
  );

  /// Complete editable whitelist, shared by persistence and projections.
  static final List<LibraryField<Object>> values = List.unmodifiable([
    title,
    alternativeTitles,
    description,
    cover,
    authors,
    genres,
    categories,
    type,
    publicationStatus,
    publicationStart,
    publicationEnd,
    chapterCount,
    volumeCount,
  ]);
}

/// Complete immutable provider result and actual execution attribution.
final class LibrarySnapshot {
  /// Keeps provider data separate from all personal changes.
  const LibrarySnapshot({
    required this.id,
    required this.details,
    required this.environment,
    required this.fetchedAt,
  });

  /// Snapshot identity used for persistent-reference retention.
  final String id;

  /// Full provider result, including noneditable counters and both cover URLs.
  final CatalogTitleDetails details;

  /// Actual executed installation, digest, settings revision and locale.
  final SourceEnvironment environment;

  /// UTC fetch completion time.
  final DateTime fetchedAt;
}

/// Effective metadata with access to each original and tri-state user value.
final class LibraryMetadata {
  /// Owns serialized overrides so consumer mutation cannot change a projection.
  LibraryMetadata(this.snapshot, Map<String, String> overrides)
    : _overrides = Map.unmodifiable(overrides);

  /// Original source data remains available for future comparison UI.
  final LibrarySnapshot snapshot;
  final Map<String, String> _overrides;

  /// Returns inherit, clear or an immutable decoded replacement.
  LibraryOverride<T> override<T>(LibraryField<T> field) {
    final encoded = _overrides[field.key];
    if (encoded == null) return const LibraryOverride.inherit();
    final value = jsonDecode(encoded);
    return value == null
        ? const LibraryOverride.clear()
        : LibraryOverride.replace(field.decode(value));
  }

  /// Applies a single field's user intent to the latest snapshot.
  T? value<T>(LibraryField<T> field) {
    final edit = override(field);
    return edit.isInherited ? field.sourceValue(snapshot.details) : edit.value;
  }
}

/// All personal state is scoped to membership, not the source catalog.
final class LibraryUserState {
  /// Projects persisted personal fields without parsing checkpoint strings.
  const LibraryUserState({
    required this.bookmarkId,
    required this.isFavorite,
    required this.rating,
    required this.note,
    required this.chapter,
    required this.volume,
    required this.readUrl,
  });

  /// Required dictionary reference.
  final String bookmarkId;

  /// Independent favorite marker.
  final bool isFavorite;

  /// Null or integer 1 through 10.
  final int? rating;

  /// One plain-text note.
  final String note;

  /// Verbatim chapter checkpoint.
  final String chapter;

  /// Verbatim volume checkpoint.
  final String volume;

  /// Verbatim user-owned saved URL, never replaced during refresh/transfer.
  final String? readUrl;
}

/// A compact local projection suitable for batch catalog overlays.
class LibraryRef {
  /// Exposes application identity and effective data without source calls.
  const LibraryRef({
    required this.id,
    required this.key,
    required this.metadata,
    required this.userState,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Library UUID, stable through source transfers.
  final String id;

  /// Current logical binding.
  final LibraryKey key;

  /// Original, user and effective metadata.
  final LibraryMetadata metadata;

  /// Membership-scoped personal values.
  final LibraryUserState userState;

  /// Monotonic local entity revision.
  final int revision;

  /// UTC creation time.
  final DateTime createdAt;

  /// UTC last committed mutation time.
  final DateTime updatedAt;
}

/// The complete local title projection, including its immutable snapshot.
final class LibraryEntry extends LibraryRef {
  /// Creates the full projection from one coherent database read.
  const LibraryEntry({
    required super.id,
    required super.key,
    required super.metadata,
    required super.userState,
    required super.revision,
    required super.createdAt,
    required super.updatedAt,
  });

  /// Complete original provider metadata and attribution.
  LibrarySnapshot get snapshot => metadata.snapshot;
}
