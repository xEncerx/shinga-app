import 'dart:math';

import 'package:meta/meta.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/core/failures/app_failure.dart';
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

/// Normalizes literal Unicode searches consistently with the SQLite function.
String normalizeLibraryText(String text) => text.trim().toLowerCase();

/// Direction shared by every supported library ordering.
enum LibrarySortDirection {
  /// Smallest values first, with absent values still last.
  ascending,

  /// Largest values first, with absent values still last.
  descending,
}

/// A closed set of supported database orderings.
@immutable
sealed class LibrarySort {
  /// Keeps direction independent of the selected field.
  const LibrarySort([this.direction = LibrarySortDirection.descending]);

  /// Database direction; UUID ties always remain ascending.
  final LibrarySortDirection direction;

  /// Returns the same field with a new direction.
  LibrarySort withDirection(LibrarySortDirection direction) => switch (this) {
    LibraryUpdatedSort() => LibraryUpdatedSort(direction),
    LibraryYearSort() => LibraryYearSort(direction),
    LibraryTitleSort() => LibraryTitleSort(direction),
    LibraryRatingSort() => LibraryRatingSort(direction),
  };

  @override
  bool operator ==(Object other) =>
      other is LibrarySort && runtimeType == other.runtimeType && direction == other.direction;

  @override
  int get hashCode => Object.hash(runtimeType, direction);
}

/// Orders by the latest local aggregate edit.
final class LibraryUpdatedSort extends LibrarySort {
  /// Defaults to recently updated first.
  const LibraryUpdatedSort([super.direction]);
}

/// Orders by the effective publication-start year.
final class LibraryYearSort extends LibrarySort {
  /// Defaults to newest publication first.
  const LibraryYearSort([super.direction]);
}

/// Orders by the displayed localized title, case-insensitively.
final class LibraryTitleSort extends LibrarySort {
  /// Defaults to alphabetic order.
  const LibraryTitleSort([super.direction = LibrarySortDirection.ascending]);
}

/// Orders by the user's own rating, not the provider rating.
final class LibraryRatingSort extends LibrarySort {
  /// Defaults to highest personal rating first.
  const LibraryRatingSort([super.direction]);
}

/// One database-owned filter and deterministic bounded ordering.
final class LibraryQuery {
  /// Combines dictionary selection, independent favorite and all-language names.
  const LibraryQuery({
    this.bookmarkId,
    this.favoriteOnly = false,
    this.text = '',
    this.locale = 'en',
    this.sort = const LibraryUpdatedSort(),
  });

  /// Null selects every bookmark.
  final String? bookmarkId;

  /// Retained domain capability, independent of bookmark membership.
  final bool favoriteOnly;

  /// Literal substring over all effective names.
  final String text;

  /// Display locale used by the exact LocalizedText fallback.
  final String locale;

  /// Supported SQL ordering.
  final LibrarySort sort;
}

/// A coherent bounded prefix; expanding it replaces rather than appends pages.
final class LibraryPage {
  /// Retains ordering and boundaries from one database query.
  LibraryPage(List<LibraryEntry> entries, {required this.hasMore})
    : entries = List.unmodifiable(entries);

  /// Currently requested committed prefix.
  final List<LibraryEntry> entries;

  /// A database sentinel proves another portion exists.
  final bool hasMore;
}

/// Stable persisted icon identities, not Flutter font code points.
enum BookmarkIcon {
  /// An outlined open book.
  book,

  /// A filled open book.
  openBook,

  /// A closed book.
  closedBook,

  /// A collection of books.
  library,

  /// A filled bookmark.
  bookmark,

  /// An outlined bookmark.
  bookmarkOutline,

  /// Multiple bookmarks.
  bookmarks,

  /// A closed folder.
  folder,

  /// An open folder.
  folderOpen,

  /// An archive box.
  archive,

  /// A checklist.
  list,

  /// A stack of layers.
  layers,

  /// An outlined completion mark.
  check,

  /// A simple tick.
  tick,

  /// A filled completion mark.
  checkCircle,

  /// An outlined clock.
  clock,

  /// A filled clock.
  clockFilled,

  /// A calendar.
  calendar,

  /// An hourglass.
  hourglass,

  /// A play symbol.
  play,

  /// A pause symbol.
  pause,

  /// A stop symbol.
  stop,

  /// A replay arrow.
  replay,

  /// A prohibition sign.
  block,

  /// A filled heart.
  heart,

  /// An outlined heart.
  heartOutline,

  /// A rounded outlined heart.
  heartRounded,

  /// An outlined broken heart.
  brokenHeart,

  /// A filled broken heart.
  brokenHeartFilled,

  /// A filled star.
  star,

  /// An outlined star.
  starOutline,

  /// A rounded outlined star.
  starRounded,

  /// A trophy.
  trophy,

  /// A medal.
  medal,

  /// A ribbon award.
  award,

  /// A crown.
  crown,

  /// A thumbs-up gesture.
  thumbUp,

  /// A thumbs-down gesture.
  thumbDown,

  /// A smiling face.
  smile,

  /// A sad face.
  sad,

  /// A flame.
  fire,

  /// A lightning bolt.
  lightning,

  /// A sun.
  sun,

  /// A moon.
  moon,

  /// A cluster of sparkles.
  sparkles,

  /// A ghost.
  ghost,

  /// A skull.
  skull,

  /// A sword.
  sword,

  /// Crossed swords.
  swords,

  /// A shield.
  shield,

  /// A filled magic wand.
  magicWand,

  /// An outlined magic wand.
  magicWandOutline,

  /// A rocket.
  rocket,

  /// A globe.
  globe,

  /// A flower.
  flower,

  /// A leaf.
  leaf,

  /// A filled coffee cup.
  coffee,

  /// An outlined coffee cup.
  coffeeOutline,

  /// A musical note.
  music,

  /// A game controller.
  gamepad,

  /// A paw print.
  paw,

  /// A fork and knife.
  food,

  /// A graduation cap.
  school,

  /// A laboratory flask.
  science,

  /// A compass.
  compass,

  /// An artist's palette.
  palette,

  /// A film clapperboard.
  movie,

  /// A flag.
  flag,

  /// A push pin.
  pin,

  /// An open eye.
  eye,

  /// A hidden eye.
  eyeOff,

  /// A padlock.
  lock,

  /// A wrapped gift.
  gift,

  /// A filled diamond.
  diamond,

  /// An outlined diamond.
  diamondOutline,

  /// A puzzle piece.
  puzzle,

  /// A light bulb.
  lightbulb,

  /// A cloud.
  cloud,

  /// A beach umbrella.
  umbrella,

  /// An anchor.
  anchor,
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
  String get id => switch (this) {
    reading => '00000000-0000-4000-8000-000000000001',
    completed => '00000000-0000-4000-8000-000000000002',
    dropped => '00000000-0000-4000-8000-000000000003',
    planning => '00000000-0000-4000-8000-000000000004',
  };

  /// Initial icon; subsequent presentation belongs to the persisted bookmark.
  BookmarkIcon get initialIcon => switch (this) {
    reading => BookmarkIcon.book,
    completed => BookmarkIcon.check,
    dropped => BookmarkIcon.brokenHeart,
    planning => BookmarkIcon.clock,
  };

  /// Initial ARGB color, editable just like a custom bookmark.
  int get initialArgb => switch (this) {
    reading => 0xff2196f3,
    completed => 0xff4caf50,
    dropped => 0xffef5350,
    planning => 0xffffa726,
  };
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
}

/// The latest inherited provider cover, retaining both remote image URLs.
final class SourceLibraryCover extends LibraryCover {
  /// Projects source provenance rather than disguising it as a custom URL.
  const SourceLibraryCover(this.cover);

  /// Original provider cover, also retained unchanged on the snapshot.
  final CatalogCover cover;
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
}

/// An immutable app-owned file addressed by portable identity.
final class AssetLibraryCover extends LibraryCover {
  /// Refers to a published asset, never a picker path.
  const AssetLibraryCover(this.assetId);

  /// Stable identity resolved locally through the asset API.
  final String assetId;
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

/// A typed editable field and its source projection.
final class LibraryField<T> {
  const LibraryField._(this.key, this._source, {this.canClear = true});

  /// Stable field identity.
  final String key;

  /// Whether explicit clear is meaningful for this field.
  final bool canClear;
  final T? Function(CatalogTitleDetails, LocaleTag) _source;

  /// Resolves the unmodified provider value in the requested locale.
  T? sourceValue(CatalogTitleDetails details, LocaleTag locale) => _source(details, locale);

  /// Title, which cannot be explicitly cleared.
  static final title = LibraryField<String>._(
    'title',
    (v, locale) => v.preview.title.resolve(locale),
    canClear: false,
  );

  /// Ordered alternative names.
  static final alternativeTitles = LibraryField<List<String>>._(
    'alternativeTitles',
    (v, _) => v.altNames,
  );

  /// Localized description.
  static final description = LibraryField<String>._(
    'description',
    (v, l) => v.description?.resolve(l),
  );

  /// Effective cover provenance.
  static final cover = LibraryField<LibraryCover>._(
    'cover',
    (v, _) => v.preview.cover == null ? null : SourceLibraryCover(v.preview.cover!),
  );

  /// Ordered authors.
  static final authors = LibraryField<List<String>>._('authors', (v, _) => v.authors);

  /// Ordered localized genres.
  static final genres = LibraryField<List<String>>._(
    'genres',
    (v, l) => List.unmodifiable(v.genres.map((e) => e.resolve(l))),
  );

  /// Ordered localized categories.
  static final categories = LibraryField<List<String>>._(
    'categories',
    (v, l) => List.unmodifiable(v.categories.map((e) => e.resolve(l))),
  );

  /// Localized type.
  static final type = LibraryField<String>._('type', (v, l) => v.type?.resolve(l));

  /// Localized publication status.
  static final publicationStatus = LibraryField<String>._(
    'publicationStatus',
    (v, l) => v.preview.status?.resolve(l),
  );

  /// Publication start.
  static final publicationStart = LibraryField<DateTime>._(
    'publicationStart',
    (v, _) => v.releasedAt,
  );

  /// Publication end.
  static final publicationEnd = LibraryField<DateTime>._('publicationEnd', (v, _) => v.endedAt);

  /// Chapter count.
  static final chapterCount = LibraryField<int>._('chapterCount', (v, _) => v.chapters);

  /// Volume count.
  static final volumeCount = LibraryField<int>._('volumeCount', (v, _) => v.volumes);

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
  /// Owns typed overrides so consumer mutation cannot change a projection.
  LibraryMetadata(this.snapshot, Map<LibraryField<Object>, LibraryOverride<Object>> overrides)
    : _overrides = Map.unmodifiable(overrides);

  /// Original source data remains available for future comparison UI.
  final LibrarySnapshot snapshot;
  final Map<LibraryField<Object>, LibraryOverride<Object>> _overrides;

  /// Returns the typed inherit, clear or replacement intent.
  LibraryOverride<T> override<T>(LibraryField<T> field) {
    final edit = _overrides[field];
    if (edit == null || edit.isInherited) return const LibraryOverride.inherit();
    final value = edit.value;
    return value == null ? const LibraryOverride.clear() : LibraryOverride.replace(value as T);
  }

  /// Applies a single field's user intent to the latest snapshot.
  T? value<T>(LibraryField<T> field, LocaleTag locale) {
    final edit = override(field);
    return edit.isInherited ? field.sourceValue(snapshot.details, locale) : edit.value;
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
