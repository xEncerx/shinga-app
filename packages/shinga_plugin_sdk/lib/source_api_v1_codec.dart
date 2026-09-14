import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/source_models.dart';
import 'package:shinga_plugin_sdk/src/taxonomy.dart';

/// Reports a safe exact Plugin API-v1 value violation.
final class SourceApiV1CodecException extends FormatException {
  /// Creates a stable failure identified by [code].
  const SourceApiV1CodecException(this.code) : super(code);

  /// The stable API-v1 rejection reason.
  final String code;
}

/// Frozen method, DTO, enum, and aggregate JSON authority for Plugin API v1.
abstract final class SourceApiV1Codec {
  /// Exact API-v1 method names in contract order.
  static const List<String> methodNames = [
    'getSearchSchema',
    'search',
    'getTitle',
    'getHome',
    'getInitialReadUrl',
  ];

  /// Maximum canonical params bytes after the worst-case wire-v1 metadata.
  ///
  /// The 1,268-byte reserve covers every field except `params`, including
  /// maximally escaped bounded identifiers and a 16-digit API version.
  static const int maxRequestBytes = PluginProtocolLimits.maxInputBytes - 1268;

  /// Maximum canonical result bytes after the exact wire-v1 success metadata.
  ///
  /// The 23-byte reserve is `{"version":1,"result":}` without the result.
  static const int maxResultBytes = PluginProtocolLimits.maxOutputBytes - 23;

  /// Validates and canonicalizes exact method parameters.
  static Object? canonicalizeMethodParams(String method, Object? value) {
    if (!methodNames.contains(method)) {
      throw const SourceApiV1CodecException('method.unknown');
    }
    final owned = _ownedJson(value, maxRequestBytes);
    switch (method) {
      case 'getSearchSchema' || 'getHome':
        _expectNull(owned);
      case 'search':
        _validateSearchRequestJson(owned);
      case 'getTitle' || 'getInitialReadUrl':
        _id(_string(owned, 'title.id'), 'title.id');
    }
    return owned;
  }

  /// Validates and canonicalizes an exact method result.
  static Object? canonicalizeMethodResult(String method, Object? value) {
    if (!methodNames.contains(method)) {
      throw const SourceApiV1CodecException('method.unknown');
    }
    final owned = _ownedJson(value, maxResultBytes);
    switch (method) {
      case 'getSearchSchema':
        _validateSearchSchemaJson(owned);
      case 'search':
        _validateSearchResultJson(owned);
      case 'getTitle':
        _validateTitleDetailsJson(owned);
      case 'getHome':
        _validateHomeJson(owned);
      case 'getInitialReadUrl':
        _decodeUri(owned, 'result');
    }
    return owned;
  }

  /// Decodes exact method parameters to author-facing values.
  static Object? decodeMethodParams(String method, Object? value) {
    return switch (method) {
      'getSearchSchema' || 'getHome' => _expectNull(value),
      'search' => decodeSearchRequest(value),
      'getTitle' || 'getInitialReadUrl' => decodeTitleId(value),
      _ => throw const SourceApiV1CodecException('method.unknown'),
    };
  }

  /// Encodes author-facing exact method parameters.
  static Object? encodeMethodParams(String method, Object? value) {
    return switch (method) {
      'getSearchSchema' || 'getHome' => _expectNull(value),
      'search' =>
        value is SourceSearchRequest
            ? encodeSearchRequest(value)
            : throw const SourceApiV1CodecException('method.params.type'),
      'getTitle' || 'getInitialReadUrl' =>
        value is SourceTitleId
            ? encodeTitleId(value)
            : throw const SourceApiV1CodecException('method.params.type'),
      _ => throw const SourceApiV1CodecException('method.unknown'),
    };
  }

  /// Decodes an exact method result to author-facing values.
  static Object? decodeMethodResult(String method, Object? value) {
    return switch (method) {
      'getSearchSchema' => decodeSearchSchema(value),
      'search' => decodeSearchResult(value),
      'getTitle' => decodeTitleDetails(value),
      'getHome' => decodeHome(value),
      'getInitialReadUrl' => _decodeUri(value, 'result'),
      _ => throw const SourceApiV1CodecException('method.unknown'),
    };
  }

  /// Encodes an author-facing exact method result.
  static Object? encodeMethodResult(String method, Object? value) {
    return switch (method) {
      'getSearchSchema' =>
        value is SourceSearchSchema
            ? encodeSearchSchema(value)
            : throw const SourceApiV1CodecException('method.result.type'),
      'search' =>
        value is SourceSearchResult
            ? encodeSearchResult(value)
            : throw const SourceApiV1CodecException('method.result.type'),
      'getTitle' =>
        value is SourceTitleDetails
            ? encodeTitleDetails(value)
            : throw const SourceApiV1CodecException('method.result.type'),
      'getHome' =>
        value is SourceHome
            ? encodeHome(value)
            : throw const SourceApiV1CodecException('method.result.type'),
      'getInitialReadUrl' =>
        value is Uri
            ? _encodeUri(value, 'result')
            : throw const SourceApiV1CodecException('method.result.type'),
      _ => throw const SourceApiV1CodecException('method.unknown'),
    };
  }

  /// Encodes a provider-local title identifier.
  static String encodeTitleId(SourceTitleId value) => _id(value.value, 'title.id');

  /// Decodes a provider-local title identifier.
  static SourceTitleId decodeTitleId(Object? value) {
    return SourceTitleId(_id(_string(value, 'title.id'), 'title.id'));
  }

  /// Encodes a source search request.
  static Map<String, Object?> encodeSearchRequest(SourceSearchRequest value) {
    final result = <String, Object?>{
      if (value.query case final query?) 'query': _boundedString(query, 4096, 'query'),
      'filters': _encodeCanonicalFilters(value.filters),
      if (value.customFilters.isNotEmpty)
        'customFilters': _encodeArbitraryObject(value.customFilters, 'customFilters'),
      if (value.sort case final sort?) 'sort': _encodeSort(sort),
      if (value.continuation != null)
        'continuation': _validatedJson(value.continuation, _maxContinuationBytes),
    };
    return _validatedMap(result, maxRequestBytes);
  }

  /// Decodes a source search request.
  static SourceSearchRequest decodeSearchRequest(Object? value) {
    final map = _closed(
      value,
      const {'query', 'filters', 'customFilters', 'sort', 'continuation'},
      const {'filters'},
      'search_request',
    );
    final custom = map['customFilters'] == null
        ? const <String, Object?>{}
        : _object(map['customFilters'], 'custom_filters');
    if (custom.length > _maxCustomFilters) {
      throw const SourceApiV1CodecException('custom_filters.too_many');
    }
    for (final key in custom.keys) {
      _id(key, 'custom_filter.id');
    }
    return SourceSearchRequest(
      query: _optionalString(map['query'], 4096, 'query'),
      filters: _decodeCanonicalFilters(map['filters']),
      customFilters: _encodeArbitraryObject(custom, 'customFilters'),
      sort: map['sort'] == null ? null : _decodeSort(map['sort']),
      continuation: map['continuation'] == null
          ? null
          : _validatedJson(map['continuation'], _maxContinuationBytes),
    );
  }

  /// Encodes one search page.
  static Map<String, Object?> encodeSearchResult(SourceSearchResult value) {
    if (value.items.length > _maxSearchItems) {
      throw const SourceApiV1CodecException('search.items.too_many');
    }
    final result = <String, Object?>{
      'items': [for (final item in value.items) _encodePreview(item)],
      if (value.nextContinuation != null)
        'nextContinuation': _validatedJson(value.nextContinuation, _maxContinuationBytes),
    };
    return _validatedMap(result, maxResultBytes);
  }

  /// Decodes one search page.
  static SourceSearchResult decodeSearchResult(Object? value) {
    final map = _closed(
      value,
      const {'items', 'nextContinuation'},
      const {'items'},
      'search_result',
    );
    final items = _list(map['items'], 'search.items', _maxSearchItems);
    return SourceSearchResult(
      items: [for (final item in items) _decodePreview(item)],
      nextContinuation: map['nextContinuation'] == null
          ? null
          : _validatedJson(map['nextContinuation'], _maxContinuationBytes),
    );
  }

  /// Encodes complete source title details.
  static Map<String, Object?> encodeTitleDetails(SourceTitleDetails value) {
    final altNames = <String, Object?>{};
    if (value.altNames.length > _maxLocales) {
      throw const SourceApiV1CodecException('alt_names.too_many_locales');
    }
    for (final entry in value.altNames.entries) {
      if (entry.value.length > _maxAlternativeNames) {
        throw const SourceApiV1CodecException('alt_names.too_many');
      }
      altNames[entry.key.value] = [
        for (final name in entry.value) _boundedString(name, _maxLocalizedValueBytes, 'alt_name'),
      ];
    }
    final result = <String, Object?>{
      'id': encodeTitleId(value.id),
      'title': _encodeLocalizedText(value.title),
      'cover': _encodeCover(value.cover),
      'status': _encodeStatus(value.status),
      'type': _encodeType(value.type),
      'altNames': altNames,
      if (value.chapters != null) 'chapters': _nonnegative(value.chapters!, 'chapters'),
      if (value.views != null) 'views': _nonnegative(value.views!, 'views'),
      if (value.volumes != null) 'volumes': _nonnegative(value.volumes!, 'volumes'),
      if (value.favorites != null) 'favorites': _nonnegative(value.favorites!, 'favorites'),
      if (value.rating != null) 'rating': _finite(value.rating!, 'rating'),
      if (value.scoredBy != null) 'scoredBy': _nonnegative(value.scoredBy!, 'scoredBy'),
      if (value.releasedAt != null) 'releasedAt': value.releasedAt!.toUtc().toIso8601String(),
      if (value.endedAt != null) 'endedAt': value.endedAt!.toUtc().toIso8601String(),
      'genres': [for (final item in value.genres) item.id],
      'categories': [for (final item in value.categories) item.id],
      'authors': _boundedStrings(value.authors, _maxAuthors, 4096, 'authors'),
      if (value.description != null)
        'description': _encodeLocalizedText(value.description!, valueBytes: _maxDescriptionBytes),
    };
    return _validatedMap(result, maxResultBytes);
  }

  /// Decodes complete source title details.
  static SourceTitleDetails decodeTitleDetails(Object? value) {
    final map = _closed(
      value,
      const {
        'id',
        'title',
        'cover',
        'status',
        'type',
        'altNames',
        'chapters',
        'views',
        'volumes',
        'favorites',
        'rating',
        'scoredBy',
        'releasedAt',
        'endedAt',
        'genres',
        'categories',
        'authors',
        'description',
      },
      const {
        'id',
        'title',
        'cover',
        'status',
        'type',
        'altNames',
        'genres',
        'categories',
        'authors',
      },
      'title_details',
    );
    final altSource = _object(map['altNames'], 'alt_names');
    if (altSource.length > _maxLocales) {
      throw const SourceApiV1CodecException('alt_names.too_many_locales');
    }
    final altNames = <LocaleTag, List<String>>{};
    for (final entry in altSource.entries) {
      final locale = LocaleTag.tryParse(entry.key);
      if (locale == null) throw const SourceApiV1CodecException('locale.invalid');
      altNames[locale] = _decodeStrings(
        entry.value,
        _maxAlternativeNames,
        _maxLocalizedValueBytes,
        'alt_names',
      );
    }
    return SourceTitleDetails(
      id: decodeTitleId(map['id']),
      title: _decodeLocalizedText(map['title']),
      cover: _decodeCover(map['cover']),
      status: _decodeStatus(map['status']),
      type: _decodeType(map['type']),
      altNames: altNames,
      chapters: _optionalNonnegativeInt(map['chapters'], 'chapters'),
      views: _optionalNonnegativeInt(map['views'], 'views'),
      volumes: _optionalNonnegativeInt(map['volumes'], 'volumes'),
      favorites: _optionalNonnegativeInt(map['favorites'], 'favorites'),
      rating: _optionalFiniteDouble(map['rating'], 'rating'),
      scoredBy: _optionalNonnegativeInt(map['scoredBy'], 'scoredBy'),
      releasedAt: _optionalDateTime(map['releasedAt'], 'releasedAt'),
      endedAt: _optionalDateTime(map['endedAt'], 'endedAt'),
      genres: _decodeTaxonomyList(map['genres'], TitleGenre.fromId, 'genres'),
      categories: _decodeTaxonomyList(map['categories'], TitleCategory.fromId, 'categories'),
      authors: _decodeStrings(map['authors'], _maxAuthors, 4096, 'authors'),
      description: map['description'] == null
          ? null
          : _decodeLocalizedText(map['description'], valueBytes: _maxDescriptionBytes),
    );
  }

  /// Encodes provider home content.
  static Map<String, Object?> encodeHome(SourceHome value) {
    if (value.sections.length > _maxHomeSections) {
      throw const SourceApiV1CodecException('home.sections.too_many');
    }
    final result = <String, Object?>{
      'sections': [
        for (final section in value.sections) _encodeHomeSection(section),
      ],
    };
    return _validatedMap(result, maxResultBytes);
  }

  /// Decodes provider home content.
  static SourceHome decodeHome(Object? value) {
    final map = _closed(value, const {'sections'}, const {'sections'}, 'home');
    final sections = _list(map['sections'], 'home.sections', _maxHomeSections);
    return SourceHome([for (final section in sections) _decodeHomeSection(section)]);
  }

  /// Encodes provider search capabilities.
  static Map<String, Object?> encodeSearchSchema(SourceSearchSchema value) {
    if (value.customFilters.length > _maxCustomFilters) {
      throw const SourceApiV1CodecException('custom_filters.too_many');
    }
    final result = <String, Object?>{
      'types': [for (final item in value.types) item.id],
      'statuses': [for (final item in value.statuses) item.id],
      'genres': [for (final item in value.genres) item.id],
      'categories': [for (final item in value.categories) item.id],
      'sorts': [for (final item in value.sorts) _encodeSortValue(item)],
      if (value.ratingRange != null) 'ratingRange': _encodeNumberRange(value.ratingRange!),
      if (value.chapterRange != null) 'chapterRange': _encodeIntRange(value.chapterRange!),
      if (value.yearRange != null) 'yearRange': _encodeIntRange(value.yearRange!),
      'customFilters': [
        for (final filter in value.customFilters) _encodeCustomFilter(filter),
      ],
    };
    return _validatedMap(result, maxResultBytes);
  }

  /// Decodes provider search capabilities.
  static SourceSearchSchema decodeSearchSchema(Object? value) {
    final map = _closed(
      value,
      const {
        'types',
        'statuses',
        'genres',
        'categories',
        'sorts',
        'ratingRange',
        'chapterRange',
        'yearRange',
        'customFilters',
      },
      const {'types', 'statuses', 'genres', 'categories', 'sorts', 'customFilters'},
      'search_schema',
    );
    return SourceSearchSchema(
      types: _decodeTaxonomyList(map['types'], TitleType.fromId, 'types'),
      statuses: _decodeTaxonomyList(map['statuses'], TitleStatus.fromId, 'statuses'),
      genres: _decodeTaxonomyList(map['genres'], TitleGenre.fromId, 'genres'),
      categories: _decodeTaxonomyList(map['categories'], TitleCategory.fromId, 'categories'),
      sorts: _decodeStringEnumList(map['sorts'], _decodeSortValue, 'sorts'),
      ratingRange: map['ratingRange'] == null ? null : _decodeNumberRange(map['ratingRange']),
      chapterRange: map['chapterRange'] == null ? null : _decodeIntRange(map['chapterRange']),
      yearRange: map['yearRange'] == null ? null : _decodeIntRange(map['yearRange']),
      customFilters: [
        for (final item in _list(map['customFilters'], 'custom_filters', _maxCustomFilters))
          _decodeCustomFilter(item),
      ],
    );
  }
}

const _maxIdBytes = 128;
const _maxUrlBytes = 4096;
const _maxLocales = 32;
const _maxLocalizedValueBytes = 4096;
const int _maxDescriptionBytes = 64 * 1024;
const _maxSearchItems = 100;
const _maxHomeSections = 32;
const _maxHomeSectionItems = 100;
const _maxAlternativeNames = 64;
const _maxAuthors = 64;
const _maxCustomFilters = 64;
const _maxCustomFilterOptions = 256;
const int _maxContinuationBytes = 16 * 1024;

Object? _expectNull(Object? value) {
  if (value != null) throw const SourceApiV1CodecException('params.must_be_null');
  return null;
}

Object? _validatedJson(Object? value, int bytes) {
  try {
    BoundedJsonCodec(maxBytes: bytes, hardMaxBytes: bytes).serializedBytes(value);
    return value;
  } on PluginProtocolException catch (error) {
    throw SourceApiV1CodecException('json.${error.code}');
  }
}

Object? _ownedJson(Object? value, int bytes) {
  try {
    return BoundedJsonCodec(
      maxBytes: bytes,
      hardMaxBytes: bytes,
    ).validateAndCopy(value);
  } on PluginProtocolException catch (error) {
    throw SourceApiV1CodecException('json.${error.code}');
  }
}

Map<String, Object?> _validatedMap(Map<String, Object?> value, int bytes) {
  _validatedJson(value, bytes);
  return value;
}

void _validateSearchRequestJson(Object? value) {
  final map = _closed(
    value,
    const {'query', 'filters', 'customFilters', 'sort', 'continuation'},
    const {'filters'},
    'search_request',
  );
  _optionalString(map['query'], 4096, 'query');
  _validateCanonicalFiltersJson(map['filters']);
  if (map['customFilters'] case final custom?) {
    final customMap = _object(custom, 'custom_filters');
    if (customMap.length > _maxCustomFilters) {
      throw const SourceApiV1CodecException('custom_filters.too_many');
    }
    for (final key in customMap.keys) {
      _id(key, 'custom_filter.id');
    }
  }
  if (map['sort'] case final sort?) _validateSortJson(sort);
  if (map['continuation'] case final continuation?) {
    _validatedJson(continuation, _maxContinuationBytes);
  }
}

void _validateSearchResultJson(Object? value) {
  final map = _closed(
    value,
    const {'items', 'nextContinuation'},
    const {'items'},
    'search_result',
  );
  _list(map['items'], 'search.items', _maxSearchItems).forEach(_validatePreviewJson);
  if (map['nextContinuation'] case final continuation?) {
    _validatedJson(continuation, _maxContinuationBytes);
  }
}

void _validateTitleDetailsJson(Object? value) {
  final map = _closed(
    value,
    const {
      'id',
      'title',
      'cover',
      'status',
      'type',
      'altNames',
      'chapters',
      'views',
      'volumes',
      'favorites',
      'rating',
      'scoredBy',
      'releasedAt',
      'endedAt',
      'genres',
      'categories',
      'authors',
      'description',
    },
    const {
      'id',
      'title',
      'cover',
      'status',
      'type',
      'altNames',
      'genres',
      'categories',
      'authors',
    },
    'title_details',
  );
  _id(_string(map['id'], 'title.id'), 'title.id');
  _validateLocalizedTextJson(map['title']);
  _validateCoverJson(map['cover']);
  _decodeStatus(map['status']);
  _decodeType(map['type']);
  final altNames = _object(map['altNames'], 'alt_names');
  if (altNames.length > _maxLocales) {
    throw const SourceApiV1CodecException('alt_names.too_many_locales');
  }
  for (final entry in altNames.entries) {
    if (LocaleTag.tryParse(entry.key) == null) {
      throw const SourceApiV1CodecException('locale.invalid');
    }
    _validateStrings(
      entry.value,
      _maxAlternativeNames,
      _maxLocalizedValueBytes,
      'alt_names',
      unique: true,
    );
  }
  _optionalNonnegativeInt(map['chapters'], 'chapters');
  _optionalNonnegativeInt(map['views'], 'views');
  _optionalNonnegativeInt(map['volumes'], 'volumes');
  _optionalNonnegativeInt(map['favorites'], 'favorites');
  _optionalFiniteDouble(map['rating'], 'rating');
  _optionalNonnegativeInt(map['scoredBy'], 'scoredBy');
  _optionalDateTime(map['releasedAt'], 'releasedAt');
  _optionalDateTime(map['endedAt'], 'endedAt');
  _validateTaxonomyList(map['genres'], TitleGenre.fromId, 'genres');
  _validateTaxonomyList(map['categories'], TitleCategory.fromId, 'categories');
  _validateStrings(map['authors'], _maxAuthors, 4096, 'authors', unique: true);
  if (map['description'] case final description?) {
    _validateLocalizedTextJson(description, valueBytes: _maxDescriptionBytes);
  }
}

void _validateHomeJson(Object? value) {
  final map = _closed(value, const {'sections'}, const {'sections'}, 'home');
  final sectionIds = <String>{};
  for (final section in _list(map['sections'], 'home.sections', _maxHomeSections)) {
    final sectionMap = _closed(
      section,
      const {'id', 'title', 'kind', 'layout', 'items'},
      const {'id', 'title', 'kind', 'layout', 'items'},
      'home.section',
    );
    final id = _id(_string(sectionMap['id'], 'home.section.id'), 'home.section.id');
    if (!sectionIds.add(id)) {
      throw const SourceApiV1CodecException('home.section.duplicate');
    }
    _validateLocalizedTextJson(sectionMap['title']);
    _decodeHomeKind(sectionMap['kind']);
    _decodeHomeLayout(sectionMap['layout']);
    _list(sectionMap['items'], 'home.items', _maxHomeSectionItems).forEach(_validatePreviewJson);
  }
}

void _validateSearchSchemaJson(Object? value) {
  final map = _closed(
    value,
    const {
      'types',
      'statuses',
      'genres',
      'categories',
      'sorts',
      'ratingRange',
      'chapterRange',
      'yearRange',
      'customFilters',
    },
    const {'types', 'statuses', 'genres', 'categories', 'sorts', 'customFilters'},
    'search_schema',
  );
  _validateTaxonomyList(map['types'], TitleType.fromId, 'types');
  _validateTaxonomyList(map['statuses'], TitleStatus.fromId, 'statuses');
  _validateTaxonomyList(map['genres'], TitleGenre.fromId, 'genres');
  _validateTaxonomyList(map['categories'], TitleCategory.fromId, 'categories');
  _validateEnumList(map['sorts'], _decodeSortValue, 'sorts');
  if (map['ratingRange'] case final range?) _validateNumberRangeJson(range);
  if (map['chapterRange'] case final range?) _validateIntRangeJson(range);
  if (map['yearRange'] case final range?) _validateIntRangeJson(range);
  final filterIds = <String>{};
  for (final filter in _list(map['customFilters'], 'custom_filters', _maxCustomFilters)) {
    final id = _validateCustomFilterJson(filter);
    if (!filterIds.add(id)) {
      throw const SourceApiV1CodecException('custom_filter.duplicate');
    }
  }
}

void _validatePreviewJson(Object? value) {
  final map = _closed(
    value,
    const {'id', 'title', 'cover', 'status'},
    const {'id', 'title', 'cover', 'status'},
    'preview',
  );
  _id(_string(map['id'], 'title.id'), 'title.id');
  _validateLocalizedTextJson(map['title']);
  _validateCoverJson(map['cover']);
  _decodeStatus(map['status']);
}

void _validateCoverJson(Object? value) {
  if (value == null) return;
  final map = _closed(value, const {'originalUrl', 'thumbnailUrl'}, const {}, 'cover');
  if (map['originalUrl'] case final url?) _decodeUri(url, 'cover.original');
  if (map['thumbnailUrl'] case final url?) _decodeUri(url, 'cover.thumbnail');
}

void _validateLocalizedTextJson(Object? value, {int valueBytes = _maxLocalizedValueBytes}) {
  final map = _object(value, 'localized_text');
  if (map.isEmpty || map.length > _maxLocales) {
    throw const SourceApiV1CodecException('localized_text.size.invalid');
  }
  for (final entry in map.entries) {
    if (LocaleTag.tryParse(entry.key) == null) {
      throw const SourceApiV1CodecException('locale.invalid');
    }
    _boundedString(
      _string(entry.value, 'localized_text.value'),
      valueBytes,
      'localized_text.value',
    );
  }
}

void _validateCanonicalFiltersJson(Object? value) {
  final map = _closed(
    value,
    const {'types', 'statuses', 'genres', 'categories', 'rating', 'chapters', 'year'},
    const {'types', 'statuses', 'genres', 'categories'},
    'filters',
  );
  _validateTaxonomyList(map['types'], TitleType.fromId, 'filters.types');
  _validateTaxonomyList(map['statuses'], TitleStatus.fromId, 'filters.statuses');
  _validateTaxonomyList(map['genres'], TitleGenre.fromId, 'filters.genres');
  _validateTaxonomyList(map['categories'], TitleCategory.fromId, 'filters.categories');
  if (map['rating'] case final range?) _validateNumberRangeJson(range);
  if (map['chapters'] case final range?) _validateIntRangeJson(range);
  if (map['year'] case final range?) _validateIntRangeJson(range);
}

void _validateSortJson(Object? value) {
  final map = _closed(value, const {'sort', 'direction'}, const {'sort', 'direction'}, 'sort');
  _decodeSortValue(map['sort']);
  _decodeSortDirection(map['direction']);
}

String _validateCustomFilterJson(Object? value) {
  final map = _closed(
    value,
    const {'id', 'label', 'kind', 'options', 'min', 'max'},
    const {'id', 'label', 'kind', 'options'},
    'custom_filter',
  );
  final id = _id(_string(map['id'], 'custom_filter.id'), 'custom_filter.id');
  _validateLocalizedTextJson(map['label']);
  final kind = _decodeCustomFilterKind(map['kind']);
  final optionIds = <String>{};
  final options = _list(map['options'], 'custom_filter.options', _maxCustomFilterOptions);
  for (final option in options) {
    final optionMap = _closed(
      option,
      const {'id', 'label'},
      const {'id', 'label'},
      'custom_filter.option',
    );
    final optionId = _id(
      _string(optionMap['id'], 'custom_filter.option.id'),
      'custom_filter.option.id',
    );
    if (!optionIds.add(optionId)) {
      throw const SourceApiV1CodecException('custom_filter.option.duplicate');
    }
    _validateLocalizedTextJson(optionMap['label']);
  }
  final min = _optionalFiniteDouble(map['min'], 'custom_filter.min');
  final max = _optionalFiniteDouble(map['max'], 'custom_filter.max');
  if (min != null && max != null && min > max) {
    throw const SourceApiV1CodecException('custom_filter.range.invalid');
  }
  final selection =
      kind == SourceCustomFilterKind.select || kind == SourceCustomFilterKind.multiSelect;
  if (selection != options.isNotEmpty) {
    throw const SourceApiV1CodecException('custom_filter.options.invalid');
  }
  final numeric = kind == SourceCustomFilterKind.number || kind == SourceCustomFilterKind.range;
  if (!numeric && (min != null || max != null)) {
    throw const SourceApiV1CodecException('custom_filter.range.invalid');
  }
  return id;
}

void _validateIntRangeJson(Object? value) {
  final map = _closed(value, const {'min', 'max'}, const {'min', 'max'}, 'int_range');
  final min = _requiredInteger(map['min'], 'range.min');
  final max = _requiredInteger(map['max'], 'range.max');
  if (min > max) throw const SourceApiV1CodecException('range.order.invalid');
}

void _validateNumberRangeJson(Object? value) {
  final map = _closed(value, const {'min', 'max'}, const {'min', 'max'}, 'number_range');
  final min = _requiredNumber(map['min'], 'range.min');
  final max = _requiredNumber(map['max'], 'range.max');
  if (min > max) throw const SourceApiV1CodecException('range.order.invalid');
}

void _validateStrings(
  Object? value,
  int max,
  int bytes,
  String code, {
  required bool unique,
}) {
  final seen = unique ? <String>{} : null;
  for (final item in _list(value, code, max)) {
    final text = _boundedString(_string(item, code), bytes, code);
    if (seen != null && !seen.add(text)) {
      throw SourceApiV1CodecException('$code.duplicate');
    }
  }
}

void _validateTaxonomyList<T>(
  Object? value,
  T? Function(String) resolve,
  String code,
) {
  final seen = <T>{};
  for (final item in _list(value, code, 1000)) {
    final resolved = resolve(_string(item, code));
    if (resolved == null) throw SourceApiV1CodecException('$code.unknown');
    if (!seen.add(resolved)) throw SourceApiV1CodecException('$code.duplicate');
  }
}

void _validateEnumList<T>(
  Object? value,
  T Function(Object?) resolve,
  String code,
) {
  final seen = <T>{};
  for (final item in _list(value, code, 1000)) {
    final resolved = resolve(item);
    if (!seen.add(resolved)) throw SourceApiV1CodecException('$code.duplicate');
  }
}

Map<String, Object?> _closed(
  Object? value,
  Set<String> allowed,
  Set<String> required,
  String code,
) {
  final map = _object(value, code);
  for (final key in map.keys) {
    if (!allowed.contains(key)) throw SourceApiV1CodecException('$code.fields.invalid');
  }
  for (final key in required) {
    if (!map.containsKey(key)) throw SourceApiV1CodecException('$code.fields.invalid');
  }
  return map;
}

Map<String, Object?> _object(Object? value, String code) {
  if (value is! Map<Object?, Object?>) throw SourceApiV1CodecException('$code.not_object');
  if (!value.keys.every((key) => key is String)) {
    throw SourceApiV1CodecException('$code.key.invalid');
  }
  return value is Map<String, Object?> ? value : value.cast<String, Object?>();
}

List<Object?> _list(Object? value, String code, int maxLength) {
  if (value is! List<Object?>) throw SourceApiV1CodecException('$code.not_list');
  if (value.length > maxLength) throw SourceApiV1CodecException('$code.too_many');
  return value;
}

String _string(Object? value, String code) {
  if (value is! String) throw SourceApiV1CodecException('$code.not_string');
  return value;
}

String _boundedString(String value, int maxBytes, String code) {
  if (value.trim().isEmpty || _utf8Bytes(value) > maxBytes) {
    throw SourceApiV1CodecException('$code.invalid');
  }
  return value;
}

String? _optionalString(Object? value, int maxBytes, String code) {
  return value == null ? null : _boundedString(_string(value, code), maxBytes, code);
}

String _id(String value, String code) => _boundedString(value, _maxIdBytes, code);

int _nonnegative(int value, String code) {
  if (value < 0 || value > PluginProtocolLimits.maxJsSafeInteger) {
    throw SourceApiV1CodecException('$code.invalid');
  }
  return value;
}

int? _optionalNonnegativeInt(Object? value, String code) {
  if (value == null) return null;
  if (value is! int) throw SourceApiV1CodecException('$code.not_integer');
  return _nonnegative(value, code);
}

double _finite(num value, String code) {
  final result = value.toDouble();
  if (!result.isFinite) throw SourceApiV1CodecException('$code.invalid');
  return result;
}

double? _optionalFiniteDouble(Object? value, String code) {
  if (value == null) return null;
  if (value is! num) throw SourceApiV1CodecException('$code.not_number');
  return _finite(value, code);
}

DateTime? _optionalDateTime(Object? value, String code) {
  if (value == null) return null;
  final source = _string(value, code);
  final parsed = DateTime.tryParse(source);
  if (parsed == null) throw SourceApiV1CodecException('$code.invalid');
  return parsed;
}

String _encodeUri(Uri value, String code) {
  if (!value.isAbsolute || (value.scheme != 'http' && value.scheme != 'https')) {
    throw SourceApiV1CodecException('$code.invalid');
  }
  return _boundedString(value.toString(), _maxUrlBytes, code);
}

Uri _decodeUri(Object? value, String code) {
  final source = _boundedString(_string(value, code), _maxUrlBytes, code);
  final uri = Uri.tryParse(source);
  if (uri == null) throw SourceApiV1CodecException('$code.invalid');
  _encodeUri(uri, code);
  return uri;
}

Map<String, Object?> _encodeLocalizedText(
  LocalizedText value, {
  int valueBytes = _maxLocalizedValueBytes,
}) {
  if (value.values.length > _maxLocales) {
    throw const SourceApiV1CodecException('localized_text.too_many_locales');
  }
  final result = <String, Object?>{};
  for (final locale in value.values.keys) {
    result[locale.value] = _boundedString(
      value.values[locale]!,
      valueBytes,
      'localized_text.value',
    );
  }
  return result;
}

LocalizedText _decodeLocalizedText(Object? value, {int valueBytes = _maxLocalizedValueBytes}) {
  final map = _object(value, 'localized_text');
  if (map.isEmpty || map.length > _maxLocales) {
    throw const SourceApiV1CodecException('localized_text.size.invalid');
  }
  final result = <LocaleTag, String>{};
  for (final entry in map.entries) {
    final locale = LocaleTag.tryParse(entry.key);
    if (locale == null) throw const SourceApiV1CodecException('locale.invalid');
    result[locale] = _boundedString(
      _string(entry.value, 'localized_text.value'),
      valueBytes,
      'localized_text.value',
    );
  }
  return LocalizedText(result);
}

Object? _encodeCover(SourceCover? value) {
  if (value == null) return null;
  return <String, Object?>{
    if (value.originalUrl != null) 'originalUrl': _encodeUri(value.originalUrl!, 'cover.original'),
    if (value.thumbnailUrl != null)
      'thumbnailUrl': _encodeUri(value.thumbnailUrl!, 'cover.thumbnail'),
  };
}

SourceCover? _decodeCover(Object? value) {
  if (value == null) return null;
  final map = _closed(value, const {'originalUrl', 'thumbnailUrl'}, const {}, 'cover');
  return SourceCover(
    originalUrl: map['originalUrl'] == null
        ? null
        : _decodeUri(map['originalUrl'], 'cover.original'),
    thumbnailUrl: map['thumbnailUrl'] == null
        ? null
        : _decodeUri(map['thumbnailUrl'], 'cover.thumbnail'),
  );
}

Map<String, Object?> _encodePreview(SourceTitlePreview value) => <String, Object?>{
  'id': SourceApiV1Codec.encodeTitleId(value.id),
  'title': _encodeLocalizedText(value.title),
  'cover': _encodeCover(value.cover),
  'status': _encodeStatus(value.status),
};

SourceTitlePreview _decodePreview(Object? value) {
  final map = _closed(
    value,
    const {'id', 'title', 'cover', 'status'},
    const {'id', 'title', 'cover', 'status'},
    'preview',
  );
  return SourceTitlePreview(
    id: SourceApiV1Codec.decodeTitleId(map['id']),
    title: _decodeLocalizedText(map['title']),
    cover: _decodeCover(map['cover']),
    status: _decodeStatus(map['status']),
  );
}

Map<String, Object?> _encodeHomeSection(SourceHomeSection value) {
  if (value.items.length > _maxHomeSectionItems) {
    throw const SourceApiV1CodecException('home.items.too_many');
  }
  return <String, Object?>{
    'id': _id(value.id, 'home.section.id'),
    'title': _encodeLocalizedText(value.title),
    'kind': _encodeHomeKind(value.kind),
    'layout': _encodeHomeLayout(value.layout),
    'items': [for (final item in value.items) _encodePreview(item)],
  };
}

SourceHomeSection _decodeHomeSection(Object? value) {
  final map = _closed(
    value,
    const {'id', 'title', 'kind', 'layout', 'items'},
    const {'id', 'title', 'kind', 'layout', 'items'},
    'home.section',
  );
  return SourceHomeSection(
    id: _id(_string(map['id'], 'home.section.id'), 'home.section.id'),
    title: _decodeLocalizedText(map['title']),
    kind: _decodeHomeKind(map['kind']),
    layout: _decodeHomeLayout(map['layout']),
    items: [
      for (final item in _list(map['items'], 'home.items', _maxHomeSectionItems))
        _decodePreview(item),
    ],
  );
}

Map<String, Object?> _encodeCanonicalFilters(SourceCanonicalFilters value) => <String, Object?>{
  'types': [for (final item in value.types) item.id],
  'statuses': [for (final item in value.statuses) item.id],
  'genres': [for (final item in value.genres) item.id],
  'categories': [for (final item in value.categories) item.id],
  if (value.rating != null) 'rating': _encodeNumberRange(value.rating!),
  if (value.chapters != null) 'chapters': _encodeIntRange(value.chapters!),
  if (value.year != null) 'year': _encodeIntRange(value.year!),
};

SourceCanonicalFilters _decodeCanonicalFilters(Object? value) {
  final map = _closed(
    value,
    const {'types', 'statuses', 'genres', 'categories', 'rating', 'chapters', 'year'},
    const {'types', 'statuses', 'genres', 'categories'},
    'filters',
  );
  return SourceCanonicalFilters(
    types: _decodeTaxonomyList(map['types'], TitleType.fromId, 'filters.types'),
    statuses: _decodeTaxonomyList(map['statuses'], TitleStatus.fromId, 'filters.statuses'),
    genres: _decodeTaxonomyList(map['genres'], TitleGenre.fromId, 'filters.genres'),
    categories: _decodeTaxonomyList(
      map['categories'],
      TitleCategory.fromId,
      'filters.categories',
    ),
    rating: map['rating'] == null ? null : _decodeNumberRange(map['rating']),
    chapters: map['chapters'] == null ? null : _decodeIntRange(map['chapters']),
    year: map['year'] == null ? null : _decodeIntRange(map['year']),
  );
}

Map<String, Object?> _encodeSort(SourceSortSelection value) => <String, Object?>{
  'sort': _encodeSortValue(value.sort),
  'direction': _encodeSortDirection(value.direction),
};

SourceSortSelection _decodeSort(Object? value) {
  final map = _closed(value, const {'sort', 'direction'}, const {'sort', 'direction'}, 'sort');
  return SourceSortSelection(
    sort: _decodeSortValue(map['sort']),
    direction: _decodeSortDirection(map['direction']),
  );
}

Map<String, Object?> _encodeCustomFilter(SourceCustomFilter value) {
  if (value.options.length > _maxCustomFilterOptions) {
    throw const SourceApiV1CodecException('custom_filter.options.too_many');
  }
  return <String, Object?>{
    'id': _id(value.id, 'custom_filter.id'),
    'label': _encodeLocalizedText(value.label),
    'kind': _encodeCustomFilterKind(value.kind),
    'options': [
      for (final option in value.options)
        <String, Object?>{
          'id': _id(option.id, 'custom_filter.option.id'),
          'label': _encodeLocalizedText(option.label),
        },
    ],
    if (value.min != null) 'min': _finite(value.min!, 'custom_filter.min'),
    if (value.max != null) 'max': _finite(value.max!, 'custom_filter.max'),
  };
}

SourceCustomFilter _decodeCustomFilter(Object? value) {
  final map = _closed(
    value,
    const {'id', 'label', 'kind', 'options', 'min', 'max'},
    const {'id', 'label', 'kind', 'options'},
    'custom_filter',
  );
  final options = _list(map['options'], 'custom_filter.options', _maxCustomFilterOptions);
  return SourceCustomFilter(
    id: _id(_string(map['id'], 'custom_filter.id'), 'custom_filter.id'),
    label: _decodeLocalizedText(map['label']),
    kind: _decodeCustomFilterKind(map['kind']),
    options: [
      for (final option in options) _decodeCustomFilterOption(option),
    ],
    min: _optionalFiniteDouble(map['min'], 'custom_filter.min'),
    max: _optionalFiniteDouble(map['max'], 'custom_filter.max'),
  );
}

SourceCustomFilterOption _decodeCustomFilterOption(Object? value) {
  final map = _closed(value, const {'id', 'label'}, const {'id', 'label'}, 'custom_filter.option');
  return SourceCustomFilterOption(
    id: _id(_string(map['id'], 'custom_filter.option.id'), 'custom_filter.option.id'),
    label: _decodeLocalizedText(map['label']),
  );
}

Map<String, Object?> _encodeIntRange(SourceIntRange value) => <String, Object?>{
  'min': _safeInteger(value.min, 'range.min'),
  'max': _safeInteger(value.max, 'range.max'),
};

SourceIntRange _decodeIntRange(Object? value) {
  final map = _closed(value, const {'min', 'max'}, const {'min', 'max'}, 'int_range');
  return SourceIntRange(
    min: _requiredInteger(map['min'], 'range.min'),
    max: _requiredInteger(map['max'], 'range.max'),
  );
}

Map<String, Object?> _encodeNumberRange(SourceNumberRange value) => <String, Object?>{
  'min': _finite(value.min, 'range.min'),
  'max': _finite(value.max, 'range.max'),
};

SourceNumberRange _decodeNumberRange(Object? value) {
  final map = _closed(value, const {'min', 'max'}, const {'min', 'max'}, 'number_range');
  return SourceNumberRange(
    min: _requiredNumber(map['min'], 'range.min'),
    max: _requiredNumber(map['max'], 'range.max'),
  );
}

int _safeInteger(int value, String code) {
  if (value < -PluginProtocolLimits.maxJsSafeInteger ||
      value > PluginProtocolLimits.maxJsSafeInteger) {
    throw SourceApiV1CodecException('$code.invalid');
  }
  return value;
}

int _requiredInteger(Object? value, String code) {
  if (value is! int) throw SourceApiV1CodecException('$code.not_integer');
  return _safeInteger(value, code);
}

double _requiredNumber(Object? value, String code) {
  if (value is! num) throw SourceApiV1CodecException('$code.not_number');
  return _finite(value, code);
}

Map<String, Object?> _encodeArbitraryObject(Map<String, Object?> value, String code) {
  if (value.length > _maxCustomFilters) {
    throw SourceApiV1CodecException('$code.too_many');
  }
  return value;
}

List<String> _boundedStrings(List<String> values, int max, int bytes, String code) {
  if (values.length > max) throw SourceApiV1CodecException('$code.too_many');
  return [for (final value in values) _boundedString(value, bytes, code)];
}

List<String> _decodeStrings(Object? value, int max, int bytes, String code) {
  return [
    for (final item in _list(value, code, max)) _boundedString(_string(item, code), bytes, code),
  ];
}

List<T> _decodeTaxonomyList<T>(
  Object? value,
  T? Function(String) resolve,
  String code,
) {
  final result = <T>[];
  final seen = <T>{};
  for (final item in _list(value, code, 1000)) {
    final resolved = resolve(_string(item, code));
    if (resolved == null) throw SourceApiV1CodecException('$code.unknown');
    if (!seen.add(resolved)) throw SourceApiV1CodecException('$code.duplicate');
    result.add(resolved);
  }
  return result;
}

List<T> _decodeStringEnumList<T>(
  Object? value,
  T Function(Object?) resolve,
  String code,
) {
  final result = <T>[];
  final seen = <T>{};
  for (final item in _list(value, code, 1000)) {
    final resolved = resolve(item);
    if (!seen.add(resolved)) throw SourceApiV1CodecException('$code.duplicate');
    result.add(resolved);
  }
  return result;
}

String _encodeStatus(TitleStatus value) => switch (value) {
  TitleStatus.anons => 'anons',
  TitleStatus.discontinued => 'discontinued',
  TitleStatus.finished => 'finished',
  TitleStatus.frozen => 'frozen',
  TitleStatus.ongoing => 'ongoing',
  TitleStatus.unknown => 'unknown',
};

TitleStatus _decodeStatus(Object? value) => switch (_string(value, 'status')) {
  'anons' => TitleStatus.anons,
  'discontinued' => TitleStatus.discontinued,
  'finished' => TitleStatus.finished,
  'frozen' => TitleStatus.frozen,
  'ongoing' => TitleStatus.ongoing,
  'unknown' => TitleStatus.unknown,
  _ => throw const SourceApiV1CodecException('status.unknown'),
};

String _encodeType(TitleType value) => switch (value) {
  TitleType.comics => 'comics',
  TitleType.doujin => 'doujin',
  TitleType.lightNovel => 'light_novel',
  TitleType.manga => 'manga',
  TitleType.manhua => 'manhua',
  TitleType.manhwa => 'manhwa',
  TitleType.novel => 'novel',
  TitleType.oneshot => 'oneshot',
  TitleType.other => 'other',
  TitleType.webtoon => 'webtoon',
};

TitleType _decodeType(Object? value) => switch (_string(value, 'type')) {
  'comics' => TitleType.comics,
  'doujin' => TitleType.doujin,
  'light_novel' => TitleType.lightNovel,
  'manga' => TitleType.manga,
  'manhua' => TitleType.manhua,
  'manhwa' => TitleType.manhwa,
  'novel' => TitleType.novel,
  'oneshot' => TitleType.oneshot,
  'other' => TitleType.other,
  'webtoon' => TitleType.webtoon,
  _ => throw const SourceApiV1CodecException('type.unknown'),
};

String _encodeHomeKind(SourceHomeSectionKind value) => switch (value) {
  SourceHomeSectionKind.recommended => 'recommended',
  SourceHomeSectionKind.latest => 'latest',
  SourceHomeSectionKind.popular => 'popular',
  SourceHomeSectionKind.trending => 'trending',
  SourceHomeSectionKind.custom => 'custom',
};

SourceHomeSectionKind _decodeHomeKind(Object? value) => switch (_string(value, 'home.kind')) {
  'recommended' => SourceHomeSectionKind.recommended,
  'latest' => SourceHomeSectionKind.latest,
  'popular' => SourceHomeSectionKind.popular,
  'trending' => SourceHomeSectionKind.trending,
  'custom' => SourceHomeSectionKind.custom,
  _ => throw const SourceApiV1CodecException('home.kind.unknown'),
};

String _encodeHomeLayout(SourceHomeSectionLayout value) => switch (value) {
  SourceHomeSectionLayout.carousel => 'carousel',
  SourceHomeSectionLayout.grid => 'grid',
};

SourceHomeSectionLayout _decodeHomeLayout(Object? value) => switch (_string(value, 'home.layout')) {
  'carousel' => SourceHomeSectionLayout.carousel,
  'grid' => SourceHomeSectionLayout.grid,
  _ => throw const SourceApiV1CodecException('home.layout.unknown'),
};

String _encodeSortValue(SourceSort value) => switch (value) {
  SourceSort.relevance => 'relevance',
  SourceSort.title => 'title',
  SourceSort.rating => 'rating',
  SourceSort.popularity => 'popularity',
  SourceSort.updated => 'updated',
  SourceSort.released => 'released',
  SourceSort.chapters => 'chapters',
};

SourceSort _decodeSortValue(Object? value) => switch (_string(value, 'sort')) {
  'relevance' => SourceSort.relevance,
  'title' => SourceSort.title,
  'rating' => SourceSort.rating,
  'popularity' => SourceSort.popularity,
  'updated' => SourceSort.updated,
  'released' => SourceSort.released,
  'chapters' => SourceSort.chapters,
  _ => throw const SourceApiV1CodecException('sort.unknown'),
};

String _encodeSortDirection(SourceSortDirection value) => switch (value) {
  SourceSortDirection.ascending => 'ascending',
  SourceSortDirection.descending => 'descending',
};

SourceSortDirection _decodeSortDirection(Object? value) =>
    switch (_string(value, 'sort.direction')) {
      'ascending' => SourceSortDirection.ascending,
      'descending' => SourceSortDirection.descending,
      _ => throw const SourceApiV1CodecException('sort.direction.unknown'),
    };

String _encodeCustomFilterKind(SourceCustomFilterKind value) => switch (value) {
  SourceCustomFilterKind.text => 'text',
  SourceCustomFilterKind.number => 'number',
  SourceCustomFilterKind.boolean => 'boolean',
  SourceCustomFilterKind.select => 'select',
  SourceCustomFilterKind.multiSelect => 'multiSelect',
  SourceCustomFilterKind.range => 'range',
};

SourceCustomFilterKind _decodeCustomFilterKind(Object? value) =>
    switch (_string(value, 'custom_filter.kind')) {
      'text' => SourceCustomFilterKind.text,
      'number' => SourceCustomFilterKind.number,
      'boolean' => SourceCustomFilterKind.boolean,
      'select' => SourceCustomFilterKind.select,
      'multiSelect' => SourceCustomFilterKind.multiSelect,
      'range' => SourceCustomFilterKind.range,
      _ => throw const SourceApiV1CodecException('custom_filter.kind.unknown'),
    };

int _utf8Bytes(String value) {
  var bytes = 0;
  for (var index = 0; index < value.length; index += 1) {
    final unit = value.codeUnitAt(index);
    if (unit <= 0x7f) {
      bytes += 1;
    } else if (unit <= 0x7ff) {
      bytes += 2;
    } else if (unit >= 0xd800 && unit <= 0xdbff && index + 1 < value.length) {
      final next = value.codeUnitAt(index + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        bytes += 4;
        index += 1;
      } else {
        bytes += 3;
      }
    } else {
      bytes += 3;
    }
  }
  return bytes;
}
