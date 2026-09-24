import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';
import 'package:shinga_plugin_sdk/src/taxonomy.dart';

/// A provider-local stable title identifier.
final class SourceTitleId {
  /// Creates a non-empty title identifier.
  SourceTitleId(this.value) {
    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, 'value', 'must not be empty');
    }
  }

  /// The provider-local identifier value.
  final String value;

  @override
  String toString() => value;
}

/// Remote images associated with a source title.
final class SourceCover {
  /// Creates a cover from optional absolute HTTP(S) URLs.
  SourceCover({this.originalUrl, this.thumbnailUrl}) {
    _validateRemoteUri(originalUrl, 'originalUrl');
    _validateRemoteUri(thumbnailUrl, 'thumbnailUrl');
  }

  /// The full-resolution image URL when supplied.
  final Uri? originalUrl;

  /// The reduced-size image URL when supplied.
  final Uri? thumbnailUrl;
}

/// A compact title returned in search and home collections.
final class SourceTitlePreview {
  /// Creates a provider-owned title preview.
  SourceTitlePreview({
    required this.id,
    required this.title,
    required this.cover,
    required this.status,
  });

  /// The provider-local title identity.
  final SourceTitleId id;

  /// Localized display titles.
  final LocalizedText title;

  /// Remote cover metadata when available.
  final SourceCover? cover;

  /// The canonical publication status.
  final TitleStatus status;
}

/// Complete provider-owned metadata for one title.
final class SourceTitleDetails {
  /// Creates title details after validating collection invariants.
  SourceTitleDetails({
    required this.id,
    required this.title,
    required this.cover,
    required this.status,
    required this.type,
    Map<LocaleTag, List<String>> altNames = const {},
    this.chapters,
    this.views,
    this.volumes,
    this.favorites,
    this.rating,
    this.scoredBy,
    this.releasedAt,
    this.endedAt,
    List<TitleGenre> genres = const [],
    List<TitleCategory> categories = const [],
    List<String> authors = const [],
    this.description,
  }) : altNames = _validateAlternativeNames(altNames),
       genres = _validateUnique(
         genres,
         'genres',
         PluginProtocolLimits.maxCollectionLength,
       ),
       categories = _validateUnique(
         categories,
         'categories',
         PluginProtocolLimits.maxCollectionLength,
       ),
       authors = _validateUnique(authors, 'authors', SourceApiV1Limits.maxAuthors) {
    for (final value in [chapters, views, volumes, favorites, scoredBy]) {
      if (value != null && value < 0) {
        throw ArgumentError.value(value, 'count', 'must not be negative');
      }
    }
    if (rating != null && !rating!.isFinite) {
      throw ArgumentError.value(rating, 'rating', 'must be finite');
    }
  }

  /// The provider-local title identity.
  final SourceTitleId id;

  /// Localized display titles.
  final LocalizedText title;

  /// Remote cover metadata when available.
  final SourceCover? cover;

  /// The canonical publication status.
  final TitleStatus status;

  /// The canonical title type.
  final TitleType type;

  /// Alternative names grouped by locale.
  final Map<LocaleTag, List<String>> altNames;

  /// Chapter count when supplied by the provider.
  final int? chapters;

  /// View count when supplied by the provider.
  final int? views;

  /// Volume count when supplied by the provider.
  final int? volumes;

  /// Favorite count when supplied by the provider.
  final int? favorites;

  /// Provider rating when supplied.
  final double? rating;

  /// Number of ratings represented by [rating].
  final int? scoredBy;

  /// Publication start time when supplied.
  final DateTime? releasedAt;

  /// Publication end time when supplied.
  final DateTime? endedAt;

  /// Canonical genres in provider order.
  final List<TitleGenre> genres;

  /// Canonical categories in provider order.
  final List<TitleCategory> categories;

  /// Author names in provider order.
  final List<String> authors;

  /// Localized description when supplied.
  final LocalizedText? description;
}

/// Semantic meaning of a provider home section.
enum SourceHomeSectionKind {
  /// Personalized or provider-recommended titles.
  recommended,

  /// Recently added or updated titles.
  latest,

  /// Provider popularity ordering.
  popular,

  /// Provider trending ordering.
  trending,

  /// A provider-specific section not aggregated globally.
  custom,
}

/// Provider-screen layout for a home section.
enum SourceHomeSectionLayout {
  /// Horizontal carousel presentation.
  carousel,

  /// Grid presentation.
  grid,
}

/// One ordered section on a provider home screen.
final class SourceHomeSection {
  /// Creates a non-empty section after validating its items.
  SourceHomeSection({
    required this.id,
    required this.title,
    required this.kind,
    required this.layout,
    required List<SourceTitlePreview> items,
  }) : items = _validatePreviewItems(
         items,
         'items',
         SourceApiV1Limits.maxHomeSectionItems,
       ) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'must not be empty');
    }
  }

  /// The provider-local stable section identifier.
  final String id;

  /// Localized section title.
  final LocalizedText title;

  /// Semantic section meaning.
  final SourceHomeSectionKind kind;

  /// Provider-screen presentation.
  final SourceHomeSectionLayout layout;

  /// Ordered title previews.
  final List<SourceTitlePreview> items;
}

/// Ordered provider home content.
final class SourceHome {
  /// Creates home content with unique section identifiers.
  SourceHome(List<SourceHomeSection> sections) : sections = _validateHomeSections(sections);

  /// Ordered provider sections.
  final List<SourceHomeSection> sections;
}

/// An inclusive integer range.
final class SourceIntRange {
  /// Creates an ordered JS-safe integer range.
  SourceIntRange({required this.min, required this.max}) {
    if (!_isJsSafe(min) || !_isJsSafe(max) || min > max) {
      throw ArgumentError('Integer range must be ordered and JS-safe.');
    }
  }

  /// Inclusive minimum.
  final int min;

  /// Inclusive maximum.
  final int max;
}

/// An inclusive finite numeric range.
final class SourceNumberRange {
  /// Creates an ordered finite numeric range.
  SourceNumberRange({required this.min, required this.max}) {
    if (!min.isFinite || !max.isFinite || min > max) {
      throw ArgumentError('Number range must be ordered and finite.');
    }
  }

  /// Inclusive minimum.
  final double min;

  /// Inclusive maximum.
  final double max;
}

/// Canonical filter selections supplied to a provider search.
final class SourceCanonicalFilters {
  /// Creates canonical selections after validating their collection invariants.
  SourceCanonicalFilters({
    List<TitleType> types = const [],
    List<TitleStatus> statuses = const [],
    List<TitleGenre> genres = const [],
    List<TitleCategory> categories = const [],
    this.rating,
    this.chapters,
    this.year,
  }) : types = _validateUnique(
         types,
         'types',
         PluginProtocolLimits.maxCollectionLength,
       ),
       statuses = _validateUnique(
         statuses,
         'statuses',
         PluginProtocolLimits.maxCollectionLength,
       ),
       genres = _validateUnique(
         genres,
         'genres',
         PluginProtocolLimits.maxCollectionLength,
       ),
       categories = _validateUnique(
         categories,
         'categories',
         PluginProtocolLimits.maxCollectionLength,
       );

  /// Selected canonical title types.
  final List<TitleType> types;

  /// Selected canonical statuses.
  final List<TitleStatus> statuses;

  /// Selected canonical genres.
  final List<TitleGenre> genres;

  /// Selected canonical categories.
  final List<TitleCategory> categories;

  /// Inclusive rating range when selected.
  final SourceNumberRange? rating;

  /// Inclusive chapter range when selected.
  final SourceIntRange? chapters;

  /// Inclusive release-year range when selected.
  final SourceIntRange? year;
}

/// Canonical search ordering.
enum SourceSort {
  /// Provider relevance ordering.
  relevance,

  /// Title ordering.
  title,

  /// Rating ordering.
  rating,

  /// Popularity ordering.
  popularity,

  /// Last-update ordering.
  updated,

  /// Release-date ordering.
  released,

  /// Chapter-count ordering.
  chapters,
}

/// Direction applied to a selected search ordering.
enum SourceSortDirection {
  /// Lowest or earliest value first.
  ascending,

  /// Highest or latest value first.
  descending,
}

/// A canonical sort and direction selection.
final class SourceSortSelection {
  /// Creates a sort selection.
  const SourceSortSelection({required this.sort, required this.direction});

  /// The selected sort semantic.
  final SourceSort sort;

  /// The selected direction.
  final SourceSortDirection direction;
}

/// A typed provider search request.
final class SourceSearchRequest {
  /// Creates a request after validating arbitrary JSON fields.
  SourceSearchRequest({
    this.query,
    SourceCanonicalFilters? filters,
    Map<String, Object?> customFilters = const {},
    this.sort,
    Object? continuation,
  }) : filters = filters ?? SourceCanonicalFilters(),
       customFilters = _validateJsonObject(
         customFilters,
         'customFilters',
         PluginProtocolLimits.maxInputBytes,
         maxEntries: SourceApiV1Limits.maxCustomFilters,
       ),
       continuation = _validateJson(
         continuation,
         'continuation',
         SourceApiV1Limits.maxContinuationBytes,
       ) {
    if (query != null && query!.trim().isEmpty) {
      throw ArgumentError.value(query, 'query', 'must not be blank');
    }
  }

  /// Optional search text.
  final String? query;

  /// Canonical filter selections.
  final SourceCanonicalFilters filters;

  /// Provider-specific filter values keyed by schema identifier.
  final Map<String, Object?> customFilters;

  /// Optional canonical ordering.
  final SourceSortSelection? sort;

  /// Opaque provider pagination state.
  final Object? continuation;
}

/// One page of provider search results.
final class SourceSearchResult {
  /// Creates a result after validating page and continuation limits.
  SourceSearchResult({
    required List<SourceTitlePreview> items,
    Object? nextContinuation,
  }) : items = _validatePreviewItems(
         items,
         'items',
         SourceApiV1Limits.maxSearchItems,
       ),
       nextContinuation = _validateJson(
         nextContinuation,
         'nextContinuation',
         SourceApiV1Limits.maxContinuationBytes,
       );

  /// Ordered title previews.
  final List<SourceTitlePreview> items;

  /// Opaque state for the next page, or `null` at the end.
  final Object? nextContinuation;
}

/// Presentation kind for one provider-specific search filter.
enum SourceCustomFilterKind {
  /// Free-form text input.
  text,

  /// Numeric input.
  number,

  /// Boolean input.
  boolean,

  /// Single-choice selection.
  select,

  /// Multiple-choice selection.
  multiSelect,

  /// Numeric range input.
  range,
}

/// One provider-specific select option.
final class SourceCustomFilterOption {
  /// Creates an option with a stable non-empty identifier.
  SourceCustomFilterOption({required this.id, required this.label}) {
    if (id.trim().isEmpty) throw ArgumentError.value(id, 'id', 'must not be empty');
  }

  /// The provider-local stable option identifier.
  final String id;

  /// Localized option label.
  final LocalizedText label;
}

/// Declarative provider-specific search filter.
final class SourceCustomFilter {
  /// Creates a filter with kind-compatible constraints.
  SourceCustomFilter({
    required this.id,
    required this.label,
    required this.kind,
    List<SourceCustomFilterOption> options = const [],
    this.min,
    this.max,
  }) : options = _validateCustomFilterOptions(options) {
    if (id.trim().isEmpty) throw ArgumentError.value(id, 'id', 'must not be empty');
    if (min != null && !min!.isFinite || max != null && !max!.isFinite) {
      throw ArgumentError('Filter bounds must be finite.');
    }
    if (min != null && max != null && min! > max!) {
      throw ArgumentError('Filter bounds must be ordered.');
    }
    final selection =
        kind == SourceCustomFilterKind.select || kind == SourceCustomFilterKind.multiSelect;
    if (selection != options.isNotEmpty) {
      throw ArgumentError('Only selection filters require non-empty options.');
    }
    final numeric = kind == SourceCustomFilterKind.number || kind == SourceCustomFilterKind.range;
    if (!numeric && (min != null || max != null)) {
      throw ArgumentError('Only numeric filters may declare bounds.');
    }
  }

  /// The provider-local stable filter identifier.
  final String id;

  /// Localized filter label.
  final LocalizedText label;

  /// Presentation and value kind.
  final SourceCustomFilterKind kind;

  /// Allowed choices for selection filters.
  final List<SourceCustomFilterOption> options;

  /// Optional inclusive numeric minimum.
  final double? min;

  /// Optional inclusive numeric maximum.
  final double? max;
}

/// Search capabilities declared by a source provider.
final class SourceSearchSchema {
  /// Creates a schema with unique validated declarations.
  SourceSearchSchema({
    List<TitleType> types = const [],
    List<TitleStatus> statuses = const [],
    List<TitleGenre> genres = const [],
    List<TitleCategory> categories = const [],
    List<SourceSort> sorts = const [],
    this.ratingRange,
    this.chapterRange,
    this.yearRange,
    List<SourceCustomFilter> customFilters = const [],
  }) : types = _validateUnique(
         types,
         'types',
         PluginProtocolLimits.maxCollectionLength,
       ),
       statuses = _validateUnique(
         statuses,
         'statuses',
         PluginProtocolLimits.maxCollectionLength,
       ),
       genres = _validateUnique(
         genres,
         'genres',
         PluginProtocolLimits.maxCollectionLength,
       ),
       categories = _validateUnique(
         categories,
         'categories',
         PluginProtocolLimits.maxCollectionLength,
       ),
       sorts = _validateUnique(
         sorts,
         'sorts',
         PluginProtocolLimits.maxCollectionLength,
       ),
       customFilters = _validateCustomFilters(customFilters);

  /// Supported canonical title types.
  final List<TitleType> types;

  /// Supported canonical publication statuses.
  final List<TitleStatus> statuses;

  /// Supported canonical genres.
  final List<TitleGenre> genres;

  /// Supported canonical categories.
  final List<TitleCategory> categories;

  /// Supported canonical sorts.
  final List<SourceSort> sorts;

  /// Supported inclusive rating range.
  final SourceNumberRange? ratingRange;

  /// Supported inclusive chapter range.
  final SourceIntRange? chapterRange;

  /// Supported inclusive release-year range.
  final SourceIntRange? yearRange;

  /// Provider-specific declarative filters.
  final List<SourceCustomFilter> customFilters;
}

void _validateRemoteUri(Uri? value, String name) {
  if (value == null) return;
  if (!SourceApiV1Validation.isRemoteUri(value)) {
    throw ArgumentError.value(value, name, 'must be an absolute HTTP(S) URI');
  }
}

List<T> _validateUnique<T>(List<T> values, String name, int maxLength) {
  if (values.length > maxLength) {
    throw ArgumentError.value(values.length, name, 'contains too many values');
  }
  _requireUnique(values, name);
  return values;
}

void _requireUnique<T>(Iterable<T> values, String name) {
  final seen = <T>{};
  for (final value in values) {
    if (!seen.add(value)) throw ArgumentError.value(value, name, 'contains a duplicate');
  }
}

Map<LocaleTag, List<String>> _validateAlternativeNames(Map<LocaleTag, List<String>> values) {
  if (values.length > SourceApiV1Limits.maxLocales) {
    throw ArgumentError.value(values.length, 'altNames', 'contains too many locales');
  }
  for (final entry in values.entries) {
    _validateUnique(entry.value, 'altNames', SourceApiV1Limits.maxAlternativeNames);
  }
  return values;
}

List<SourceTitlePreview> _validatePreviewItems(
  List<SourceTitlePreview> values,
  String name,
  int maxLength,
) {
  if (values.length > maxLength) {
    throw ArgumentError.value(values.length, name, 'contains too many values');
  }
  _requireUnique(values.map((preview) => preview.id.value), name);
  return values;
}

List<SourceHomeSection> _validateHomeSections(List<SourceHomeSection> values) {
  if (values.length > SourceApiV1Limits.maxHomeSections) {
    throw ArgumentError.value(values.length, 'sections', 'contains too many values');
  }
  _requireUnique(values.map((section) => section.id), 'sections');
  return values;
}

List<SourceCustomFilterOption> _validateCustomFilterOptions(
  List<SourceCustomFilterOption> values,
) {
  if (values.length > SourceApiV1Limits.maxCustomFilterOptions) {
    throw ArgumentError.value(values.length, 'options', 'contains too many values');
  }
  _requireUnique(values.map((option) => option.id), 'options');
  return values;
}

List<SourceCustomFilter> _validateCustomFilters(List<SourceCustomFilter> values) {
  if (values.length > SourceApiV1Limits.maxCustomFilters) {
    throw ArgumentError.value(values.length, 'customFilters', 'contains too many values');
  }
  _requireUnique(values.map((filter) => filter.id), 'customFilters');
  return values;
}

Map<String, Object?> _validateJsonObject(
  Map<String, Object?> value,
  String name,
  int maxBytes, {
  int? maxEntries,
}) {
  if (maxEntries != null && value.length > maxEntries) {
    throw ArgumentError.value(value.length, name, 'contains too many entries');
  }
  _validateJson(value, name, maxBytes);
  return value;
}

Object? _validateJson(Object? value, String name, int maxBytes) {
  try {
    BoundedJsonCodec(
      maxBytes: maxBytes,
      hardMaxBytes: maxBytes,
    ).serializedBytes(value);
    return value;
  } on PluginProtocolException {
    throw ArgumentError.value(value, name, 'must be bounded JSON-compatible data');
  }
}

bool _isJsSafe(int value) =>
    value >= -PluginProtocolLimits.maxJsSafeInteger &&
    value <= PluginProtocolLimits.maxJsSafeInteger;
