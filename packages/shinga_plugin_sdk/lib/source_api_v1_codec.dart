import 'dart:collection';

import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';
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

  /// Captures one immutable canonical graph for worker admission.
  static Object? canonicalizeMethodParams(String method, Object? value) {
    _validateCanonicalMethodParams(method, value);
    final canonical = _captureCanonicalJson(
      method,
      value,
      maxRequestBytes,
      isResult: false,
    );
    _validateCanonicalMethodParams(method, canonical);
    _normalizeCanonicalMethodParams(method, canonical);
    _validatedJson(canonical, maxRequestBytes);
    return _freezeCanonicalJson(canonical);
  }

  /// Validates and canonicalizes an exact method result.
  static Object? canonicalizeMethodResult(String method, Object? value) {
    _validateCanonicalMethodResult(method, value);
    final canonical = _captureCanonicalJson(
      method,
      value,
      maxResultBytes,
      isResult: true,
    );
    _validateCanonicalMethodResult(method, canonical);
    _normalizeCanonicalMethodResult(method, canonical);
    _validatedJson(canonical, maxResultBytes);
    return _freezeCanonicalJson(canonical);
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
    _validateSearchRequestDto(value);
    final output = _ApiV1JsonOutput(maxRequestBytes);
    final result = output.object();
    if (value.query case final query?) {
      result.addScalar('query', _boundedString(query, 4096, 'query'));
    }
    _writeCanonicalFilters(result, 'filters', value.filters);
    if (value.customFilters.isNotEmpty) {
      _validateCustomFilterValueKeys(value.customFilters);
      result.addExistingJson(
        'customFilters',
        value.customFilters,
        validate: (captured) {
          _validateCustomFilterValueKeys(captured! as Map<String, Object?>);
        },
      );
    }
    if (value.sort case final sort?) _writeSort(result, 'sort', sort);
    if (value.continuation != null) {
      result.addExistingJson(
        'continuation',
        value.continuation,
        maxChildBytes: _maxContinuationBytes,
      );
    }
    return result.value;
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
        : _object(
            map['customFilters'],
            'custom_filters',
            maxLength: _maxCustomFilters,
          );
    for (final key in custom.keys) {
      _id(key, 'custom_filter.id');
    }
    try {
      return SourceSearchRequest(
        query: _optionalString(map['query'], 4096, 'query'),
        filters: _decodeCanonicalFilters(map['filters']),
        customFilters: custom,
        sort: map['sort'] == null ? null : _decodeSort(map['sort']),
        continuation: map['continuation'],
      );
      // Public DTO constructors report release-mode invariant failures as ArgumentError.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      throw const SourceApiV1CodecException('search_request.invalid');
    }
  }

  /// Encodes one search page.
  static Map<String, Object?> encodeSearchResult(SourceSearchResult value) {
    _validateSearchResultDto(value);
    final output = _ApiV1JsonOutput(maxResultBytes);
    final result = output.object();
    final items = result.addList('items');
    final itemIds = <String>{};
    var itemCount = 0;
    for (final item in value.items) {
      if (itemCount >= _maxSearchItems) {
        throw const SourceApiV1CodecException('search.items.too_many');
      }
      final id = _id(item.id.value, 'title.id');
      if (!itemIds.add(id)) throw const SourceApiV1CodecException('search.items.duplicate');
      itemCount += 1;
      _writePreview(items.addObject(), item);
    }
    if (value.nextContinuation != null) {
      result.addExistingJson(
        'nextContinuation',
        value.nextContinuation,
        maxChildBytes: _maxContinuationBytes,
      );
    }
    return result.value;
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
    final decodedItems = <SourceTitlePreview>[];
    final itemIds = <String>{};
    for (final item in items) {
      final preview = _decodePreview(item);
      if (!itemIds.add(preview.id.value)) {
        throw const SourceApiV1CodecException('search.item.duplicate');
      }
      decodedItems.add(preview);
    }
    try {
      return SourceSearchResult(
        items: decodedItems,
        nextContinuation: map['nextContinuation'],
      );
      // Public DTO constructors report release-mode invariant failures as ArgumentError.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      throw const SourceApiV1CodecException('search_result.invalid');
    }
  }

  /// Encodes complete source title details.
  static Map<String, Object?> encodeTitleDetails(SourceTitleDetails value) {
    _validateTitleDetailsDto(value);
    if (value.altNames.length > _maxLocales) {
      throw const SourceApiV1CodecException('alt_names.too_many_locales');
    }
    final output = _ApiV1JsonOutput(maxResultBytes);
    final result = output.object();
    // The field order is part of the frozen wire representation.
    // ignore: cascade_invocations
    result.addScalar('id', encodeTitleId(value.id));
    _writeLocalizedText(result, 'title', value.title);
    _writeCover(result, 'cover', value.cover);
    result
      ..addScalar('status', _encodeStatus(value.status))
      ..addScalar('type', _encodeType(value.type));
    final altNames = result.addObject('altNames');
    final altLocales = <LocaleTag>{};
    var localeCount = 0;
    for (final entry in value.altNames.entries) {
      if (localeCount >= _maxLocales) {
        throw const SourceApiV1CodecException('alt_names.too_many_locales');
      }
      if (!altLocales.add(entry.key)) {
        throw const SourceApiV1CodecException('locale.duplicate');
      }
      localeCount += 1;
      final names = altNames.addList(entry.key.value);
      _writeStrings(
        names,
        entry.value,
        maxLength: _maxAlternativeNames,
        code: 'alt_names',
        unique: true,
        maxBytes: _maxLocalizedValueBytes,
      );
    }
    if (value.chapters != null) {
      result.addScalar('chapters', _nonnegative(value.chapters!, 'chapters'));
    }
    if (value.views != null) result.addScalar('views', _nonnegative(value.views!, 'views'));
    if (value.volumes != null) {
      result.addScalar('volumes', _nonnegative(value.volumes!, 'volumes'));
    }
    if (value.favorites != null) {
      result.addScalar('favorites', _nonnegative(value.favorites!, 'favorites'));
    }
    if (value.rating != null) result.addScalar('rating', _finite(value.rating!, 'rating'));
    if (value.scoredBy != null) {
      result.addScalar('scoredBy', _nonnegative(value.scoredBy!, 'scoredBy'));
    }
    if (value.releasedAt != null) {
      result.addScalar('releasedAt', value.releasedAt!.toUtc().toIso8601String());
    }
    if (value.endedAt != null) {
      result.addScalar('endedAt', value.endedAt!.toUtc().toIso8601String());
    }
    _writeStrings(
      result.addList('genres'),
      value.genres.map((item) => item.id),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'genres',
      unique: true,
    );
    _writeStrings(
      result.addList('categories'),
      value.categories.map((item) => item.id),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'categories',
      unique: true,
    );
    _writeStrings(
      result.addList('authors'),
      value.authors,
      maxLength: _maxAuthors,
      code: 'authors',
      unique: true,
      maxBytes: 4096,
    );
    if (value.description != null) {
      _writeLocalizedText(
        result,
        'description',
        value.description!,
        valueBytes: _maxDescriptionBytes,
      );
    }
    return result.value;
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
    final altSource = _object(
      map['altNames'],
      'alt_names',
      maxLength: _maxLocales,
      tooManyCode: 'alt_names.too_many_locales',
    );
    final altNames = <LocaleTag, List<String>>{};
    for (final entry in altSource.entries) {
      final locale = LocaleTag.tryParse(entry.key);
      if (locale == null) throw const SourceApiV1CodecException('locale.invalid');
      if (altNames.containsKey(locale)) {
        throw const SourceApiV1CodecException('locale.duplicate');
      }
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
    _validateHomeDto(value);
    final output = _ApiV1JsonOutput(maxResultBytes);
    final result = output.object();
    final sections = result.addList('sections');
    final sectionIds = <String>{};
    var sectionCount = 0;
    for (final section in value.sections) {
      if (sectionCount >= _maxHomeSections) {
        throw const SourceApiV1CodecException('home.sections.too_many');
      }
      final id = _id(section.id, 'home.section.id');
      if (!sectionIds.add(id)) {
        throw const SourceApiV1CodecException('home.sections.duplicate');
      }
      sectionCount += 1;
      _writeHomeSection(sections.addObject(), section);
    }
    return result.value;
  }

  /// Decodes provider home content.
  static SourceHome decodeHome(Object? value) {
    final map = _closed(value, const {'sections'}, const {'sections'}, 'home');
    final sections = _list(map['sections'], 'home.sections', _maxHomeSections);
    final decodedSections = <SourceHomeSection>[];
    final sectionIds = <String>{};
    for (final section in sections) {
      final decoded = _decodeHomeSection(section);
      if (!sectionIds.add(decoded.id)) {
        throw const SourceApiV1CodecException('home.section.duplicate');
      }
      decodedSections.add(decoded);
    }
    return SourceHome(decodedSections);
  }

  /// Encodes provider search capabilities.
  static Map<String, Object?> encodeSearchSchema(SourceSearchSchema value) {
    _validateSearchSchemaDto(value);
    final output = _ApiV1JsonOutput(maxResultBytes);
    final result = output.object();
    _writeStrings(
      result.addList('types'),
      value.types.map((item) => item.id),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'types',
      unique: true,
    );
    _writeStrings(
      result.addList('statuses'),
      value.statuses.map((item) => item.id),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'statuses',
      unique: true,
    );
    _writeStrings(
      result.addList('genres'),
      value.genres.map((item) => item.id),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'genres',
      unique: true,
    );
    _writeStrings(
      result.addList('categories'),
      value.categories.map((item) => item.id),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'categories',
      unique: true,
    );
    _writeStrings(
      result.addList('sorts'),
      value.sorts.map(_encodeSortValue),
      maxLength: PluginProtocolLimits.maxCollectionLength,
      code: 'sorts',
      unique: true,
    );
    if (value.ratingRange != null) {
      _writeNumberRange(result, 'ratingRange', value.ratingRange!);
    }
    if (value.chapterRange != null) {
      _writeIntRange(result, 'chapterRange', value.chapterRange!);
    }
    if (value.yearRange != null) _writeIntRange(result, 'yearRange', value.yearRange!);
    final customFilters = result.addList('customFilters');
    final filterIds = <String>{};
    var filterCount = 0;
    for (final filter in value.customFilters) {
      if (filterCount >= _maxCustomFilters) {
        throw const SourceApiV1CodecException('custom_filters.too_many');
      }
      final id = _id(filter.id, 'custom_filter.id');
      if (!filterIds.add(id)) {
        throw const SourceApiV1CodecException('custom_filters.duplicate');
      }
      filterCount += 1;
      _writeCustomFilter(customFilters.addObject(), filter);
    }
    return result.value;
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
      types: _decodeTaxonomyList(map['types'], _resolveType, 'types'),
      statuses: _decodeTaxonomyList(map['statuses'], _resolveStatus, 'statuses'),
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

void _validateCanonicalMethodParams(String method, Object? value) {
  if (!SourceApiV1Codec.methodNames.contains(method)) {
    throw const SourceApiV1CodecException('method.unknown');
  }
  switch (method) {
    case 'getSearchSchema' || 'getHome':
      _expectNull(value);
    case 'search':
      _validateSearchRequestJson(value);
    case 'getTitle' || 'getInitialReadUrl':
      _id(_string(value, 'title.id'), 'title.id');
  }
}

void _validateCanonicalMethodResult(String method, Object? value) {
  if (!SourceApiV1Codec.methodNames.contains(method)) {
    throw const SourceApiV1CodecException('method.unknown');
  }
  switch (method) {
    case 'getSearchSchema':
      _validateSearchSchemaJson(value);
    case 'search':
      _validateSearchResultJson(value);
    case 'getTitle':
      _validateTitleDetailsJson(value);
    case 'getHome':
      _validateHomeJson(value);
    case 'getInitialReadUrl':
      _decodeUri(value, 'result');
  }
}

void _validateSearchRequestDto(SourceSearchRequest value) {
  if (value.query case final query?) _boundedString(query, 4096, 'query');
  _validateCanonicalFiltersDto(value.filters);
  if (value.customFilters.length > _maxCustomFilters) {
    throw const SourceApiV1CodecException('customFilters.too_many');
  }
  for (final key in value.customFilters.keys) {
    _id(key, 'custom_filter.id');
  }
  if (value.continuation != null) {
    _validatedJson(value.continuation, _maxContinuationBytes);
  }
}

void _validateCustomFilterValueKeys(Map<String, Object?> values) {
  var count = 0;
  for (final key in values.keys) {
    if (count >= _maxCustomFilters) {
      throw const SourceApiV1CodecException('customFilters.too_many');
    }
    _id(key, 'custom_filter.id');
    count += 1;
  }
}

void _validateSearchResultDto(SourceSearchResult value) {
  _validatePreviewItemsDto(value.items, _maxSearchItems, 'search.items');
  if (value.nextContinuation != null) {
    _validatedJson(value.nextContinuation, _maxContinuationBytes);
  }
}

void _validateTitleDetailsDto(SourceTitleDetails value) {
  if (value.altNames.length > _maxLocales) {
    throw const SourceApiV1CodecException('alt_names.too_many_locales');
  }
  for (final entry in value.altNames.entries) {
    _validateUniqueDto(entry.value, _maxAlternativeNames, 'alt_names');
    for (final name in entry.value) {
      _boundedString(name, _maxLocalizedValueBytes, 'alt_name');
    }
  }
  _validateUniqueDto(value.genres, PluginProtocolLimits.maxCollectionLength, 'genres');
  _validateUniqueDto(value.categories, PluginProtocolLimits.maxCollectionLength, 'categories');
  _validateUniqueDto(value.authors, _maxAuthors, 'authors');
  for (final author in value.authors) {
    _boundedString(author, 4096, 'authors');
  }
}

void _validateHomeDto(SourceHome value) {
  if (value.sections.length > _maxHomeSections) {
    throw const SourceApiV1CodecException('home.sections.too_many');
  }
  final sectionIds = <String>{};
  for (final section in value.sections) {
    final id = _id(section.id, 'home.section.id');
    if (!sectionIds.add(id)) {
      throw const SourceApiV1CodecException('home.sections.duplicate');
    }
    _validatePreviewItemsDto(section.items, _maxHomeSectionItems, 'home.items');
  }
}

void _validateSearchSchemaDto(SourceSearchSchema value) {
  _validateUniqueDto(value.types, PluginProtocolLimits.maxCollectionLength, 'types');
  _validateUniqueDto(value.statuses, PluginProtocolLimits.maxCollectionLength, 'statuses');
  _validateUniqueDto(value.genres, PluginProtocolLimits.maxCollectionLength, 'genres');
  _validateUniqueDto(value.categories, PluginProtocolLimits.maxCollectionLength, 'categories');
  _validateUniqueDto(value.sorts, PluginProtocolLimits.maxCollectionLength, 'sorts');
  if (value.customFilters.length > _maxCustomFilters) {
    throw const SourceApiV1CodecException('custom_filters.too_many');
  }
  final filterIds = <String>{};
  for (final filter in value.customFilters) {
    final id = _id(filter.id, 'custom_filter.id');
    if (!filterIds.add(id)) {
      throw const SourceApiV1CodecException('custom_filters.duplicate');
    }
    _validateCustomFilterDto(filter);
  }
}

void _validateCanonicalFiltersDto(SourceCanonicalFilters value) {
  _validateUniqueDto(value.types, PluginProtocolLimits.maxCollectionLength, 'filters.types');
  _validateUniqueDto(value.statuses, PluginProtocolLimits.maxCollectionLength, 'filters.statuses');
  _validateUniqueDto(value.genres, PluginProtocolLimits.maxCollectionLength, 'filters.genres');
  _validateUniqueDto(
    value.categories,
    PluginProtocolLimits.maxCollectionLength,
    'filters.categories',
  );
}

void _validatePreviewItemsDto(
  List<SourceTitlePreview> values,
  int maxLength,
  String code,
) {
  if (values.length > maxLength) {
    throw SourceApiV1CodecException('$code.too_many');
  }
  final ids = <String>{};
  for (final value in values) {
    final id = _id(value.id.value, 'title.id');
    if (!ids.add(id)) throw SourceApiV1CodecException('$code.duplicate');
  }
}

void _validateCustomFilterDto(SourceCustomFilter value) {
  _id(value.id, 'custom_filter.id');
  _validateUniqueDto(value.options, _maxCustomFilterOptions, 'custom_filter.options');
  final optionIds = <String>{};
  for (final option in value.options) {
    final id = _id(option.id, 'custom_filter.option.id');
    if (!optionIds.add(id)) {
      throw const SourceApiV1CodecException('custom_filter.option.duplicate');
    }
  }
  final selection =
      value.kind == SourceCustomFilterKind.select ||
      value.kind == SourceCustomFilterKind.multiSelect;
  if (selection != value.options.isNotEmpty) {
    throw const SourceApiV1CodecException('custom_filter.options.invalid');
  }
  final numeric =
      value.kind == SourceCustomFilterKind.number || value.kind == SourceCustomFilterKind.range;
  if (!numeric && (value.min != null || value.max != null)) {
    throw const SourceApiV1CodecException('custom_filter.range.invalid');
  }
  if (value.min != null && value.max != null && value.min! > value.max!) {
    throw const SourceApiV1CodecException('custom_filter.range.invalid');
  }
}

void _validateUniqueDto<T>(List<T> values, int maxLength, String code) {
  if (values.length > maxLength) {
    throw SourceApiV1CodecException('$code.too_many');
  }
  final seen = <T>{};
  for (final value in values) {
    if (!seen.add(value)) throw SourceApiV1CodecException('$code.duplicate');
  }
}

const int _maxIdBytes = SourceApiV1Limits.maxIdBytes;
const int _maxUrlBytes = SourceApiV1Limits.maxUrlBytes;
const int _maxLocales = SourceApiV1Limits.maxLocales;
const int _maxLocalizedValueBytes = SourceApiV1Limits.maxLocalizedValueBytes;
const int _maxDescriptionBytes = SourceApiV1Limits.maxDescriptionBytes;
const int _maxSearchItems = SourceApiV1Limits.maxSearchItems;
const int _maxHomeSections = SourceApiV1Limits.maxHomeSections;
const int _maxHomeSectionItems = SourceApiV1Limits.maxHomeSectionItems;
const int _maxAlternativeNames = SourceApiV1Limits.maxAlternativeNames;
const int _maxAuthors = SourceApiV1Limits.maxAuthors;
const int _maxCustomFilters = SourceApiV1Limits.maxCustomFilters;
const int _maxCustomFilterOptions = SourceApiV1Limits.maxCustomFilterOptions;
const int _maxContinuationBytes = SourceApiV1Limits.maxContinuationBytes;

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

Object? _captureCanonicalJson(
  String method,
  Object? value,
  int maxBytes, {
  required bool isResult,
}) {
  try {
    return BoundedJsonCodec(
      maxBytes: maxBytes,
      hardMaxBytes: maxBytes,
    ).validateAndCopyMutable(
      value,
      validateContainer: (List<Object?> path, int length) {
        final limit = _canonicalCollectionLimit(method, path, isResult: isResult);
        if (limit != null && length > limit.$1) {
          throw SourceApiV1CodecException(limit.$2);
        }
      },
      subtreeByteLimit: (path) =>
          path.length == 1 && (path.single == 'continuation' || path.single == 'nextContinuation')
          ? _maxContinuationBytes
          : null,
    );
  } on PluginProtocolException catch (error) {
    throw SourceApiV1CodecException('json.${error.code}');
  }
}

/// Returns the semantic collection ceiling at an API-v1 JSON traversal path.
///
/// The capture visitor invokes this before allocating a container copy, so a
/// lazy collection that grows after the initial semantic read cannot consume
/// the generic JSON budget before its API-specific ceiling rejects it.
(int, String)? _canonicalCollectionLimit(
  String method,
  List<Object?> path, {
  required bool isResult,
}) {
  if (path.isEmpty) {
    return switch (method) {
      'search' => (
        isResult ? 2 : 5,
        isResult ? 'search_result.fields.invalid' : 'search_request.fields.invalid',
      ),
      'getSearchSchema' => (9, 'search_schema.fields.invalid'),
      'getTitle' => (17, 'title_details.fields.invalid'),
      'getHome' => (1, 'home.fields.invalid'),
      'getInitialReadUrl' => null,
      _ => null,
    };
  }

  if (path.first == 'continuation' || path.first == 'nextContinuation') return null;
  if (method == 'search' && !isResult && path.first == 'customFilters' && path.length > 1) {
    return null;
  }

  final key = path.last;
  if (key == 'filters') return (7, 'filters.fields.invalid');
  if (key == 'customFilters') {
    return (
      _maxCustomFilters,
      method == 'search' ? 'customFilters.too_many' : 'custom_filters.too_many',
    );
  }
  if (key == 'items') {
    return (
      _maxSearchItems,
      method == 'search' ? 'search.items.too_many' : 'home.items.too_many',
    );
  }
  if (key == 'sections') return (_maxHomeSections, 'home.sections.too_many');
  if (key == 'options') return (_maxCustomFilterOptions, 'custom_filter.options.too_many');
  if (key == 'altNames') return (_maxLocales, 'alt_names.too_many_locales');
  if (path.length >= 2 && path[path.length - 2] == 'altNames') {
    return (_maxAlternativeNames, 'alt_names.too_many');
  }
  if (key == 'authors') return (_maxAuthors, 'authors.too_many');
  if (key == 'title' || key == 'label' || key == 'description') {
    return (_maxLocales, 'localized_text.size.invalid');
  }
  if (key == 'cover') return (2, 'cover.fields.invalid');
  if (key == 'sort') return (2, 'sort.fields.invalid');
  if (key == 'ratingRange') return (2, 'number_range.fields.invalid');
  if (key == 'chapterRange' || key == 'yearRange') {
    return (2, 'int_range.fields.invalid');
  }
  if (key is int && path.length >= 2) {
    final parentKey = path[path.length - 2];
    if (parentKey == 'items') return (4, 'preview.fields.invalid');
    if (parentKey == 'sections') return (5, 'home.section.fields.invalid');
    if (parentKey == 'customFilters') return (6, 'custom_filter.fields.invalid');
    if (parentKey == 'options') return (2, 'custom_filter.option.fields.invalid');
  }
  return null;
}

void _normalizeCanonicalMethodParams(String method, Object? value) {
  if (method != 'search') return;
  final request = value! as Map<String, Object?>;
  _normalizeCanonicalFilters(request['filters']);
}

void _normalizeCanonicalMethodResult(String method, Object? value) {
  switch (method) {
    case 'getSearchSchema':
      final schema = value! as Map<String, Object?>;
      _normalizeTaxonomyList(schema['types'], (id) => _resolveType(id).id);
      _normalizeTaxonomyList(schema['statuses'], (id) => _resolveStatus(id).id);
      _normalizeTaxonomyList(schema['genres'], (id) => TitleGenre.fromId(id)?.id);
      _normalizeTaxonomyList(schema['categories'], (id) => TitleCategory.fromId(id)?.id);
    case 'search':
      final result = value! as Map<String, Object?>;
      (result['items']! as List<Object?>).forEach(_normalizePreview);
    case 'getTitle':
      final details = value! as Map<String, Object?>;
      details['status'] = _resolveStatus(details['status']! as String).id;
      details['type'] = _resolveType(details['type']! as String).id;
      _normalizeTaxonomyList(details['genres'], (id) => TitleGenre.fromId(id)?.id);
      _normalizeTaxonomyList(details['categories'], (id) => TitleCategory.fromId(id)?.id);
    case 'getHome':
      final home = value! as Map<String, Object?>;
      for (final section in home['sections']! as List<Object?>) {
        final sectionMap = section! as Map<String, Object?>;
        (sectionMap['items']! as List<Object?>).forEach(_normalizePreview);
      }
    case 'getInitialReadUrl':
      break;
  }
}

void _normalizeCanonicalFilters(Object? value) {
  final filters = value! as Map<String, Object?>;
  _normalizeTaxonomyList(filters['types'], (id) => _resolveType(id).id);
  _normalizeTaxonomyList(filters['statuses'], (id) => _resolveStatus(id).id);
  _normalizeTaxonomyList(filters['genres'], (id) => TitleGenre.fromId(id)?.id);
  _normalizeTaxonomyList(filters['categories'], (id) => TitleCategory.fromId(id)?.id);
}

void _normalizePreview(Object? value) {
  final preview = value! as Map<String, Object?>;
  preview['status'] = _resolveStatus(preview['status']! as String).id;
}

void _normalizeTaxonomyList(
  Object? value,
  String? Function(String) resolveId,
) {
  final values = value! as List<Object?>;
  var retained = 0;
  for (final item in values) {
    final resolved = resolveId(item! as String);
    if (resolved != null) values[retained++] = resolved;
  }
  if (retained != values.length) values.length = retained;
}

Object? _freezeCanonicalJson(Object? value) {
  if (value is List<Object?>) {
    for (var index = 0; index < value.length; index += 1) {
      value[index] = _freezeCanonicalJson(value[index]);
    }
    return UnmodifiableListView(value);
  }
  if (value is Map<String, Object?>) {
    for (final entry in value.entries) {
      value[entry.key] = _freezeCanonicalJson(entry.value);
    }
    return UnmodifiableMapView(value);
  }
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
    final customMap = _object(
      custom,
      'custom_filters',
      maxLength: _maxCustomFilters,
    );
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
  final itemIds = <String>{};
  for (final item in _list(map['items'], 'search.items', _maxSearchItems)) {
    final id = _validatePreviewJson(item);
    if (!itemIds.add(id)) {
      throw const SourceApiV1CodecException('search.item.duplicate');
    }
  }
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
  final altNames = _object(
    map['altNames'],
    'alt_names',
    maxLength: _maxLocales,
    tooManyCode: 'alt_names.too_many_locales',
  );
  final altLocales = <LocaleTag>{};
  for (final entry in altNames.entries) {
    final locale = LocaleTag.tryParse(entry.key);
    if (locale == null) {
      throw const SourceApiV1CodecException('locale.invalid');
    }
    if (!altLocales.add(locale)) {
      throw const SourceApiV1CodecException('locale.duplicate');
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
    final itemIds = <String>{};
    for (final item in _list(sectionMap['items'], 'home.items', _maxHomeSectionItems)) {
      final itemId = _validatePreviewJson(item);
      if (!itemIds.add(itemId)) {
        throw const SourceApiV1CodecException('home.item.duplicate');
      }
    }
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
  _validateTaxonomyList(map['types'], _resolveType, 'types');
  _validateTaxonomyList(map['statuses'], _resolveStatus, 'statuses');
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

String _validatePreviewJson(Object? value) {
  final map = _closed(
    value,
    const {'id', 'title', 'cover', 'status'},
    const {'id', 'title', 'cover', 'status'},
    'preview',
  );
  final id = _id(_string(map['id'], 'title.id'), 'title.id');
  _validateLocalizedTextJson(map['title']);
  _validateCoverJson(map['cover']);
  _decodeStatus(map['status']);
  return id;
}

void _validateCoverJson(Object? value) {
  if (value == null) return;
  final map = _closed(value, const {'originalUrl', 'thumbnailUrl'}, const {}, 'cover');
  if (map['originalUrl'] case final url?) _decodeUri(url, 'cover.original');
  if (map['thumbnailUrl'] case final url?) _decodeUri(url, 'cover.thumbnail');
}

void _validateLocalizedTextJson(Object? value, {int valueBytes = _maxLocalizedValueBytes}) {
  final map = _object(
    value,
    'localized_text',
    maxLength: _maxLocales,
    tooManyCode: 'localized_text.size.invalid',
  );
  if (map.isEmpty) {
    throw const SourceApiV1CodecException('localized_text.size.invalid');
  }
  final locales = <LocaleTag>{};
  for (final entry in map.entries) {
    final locale = LocaleTag.tryParse(entry.key);
    if (locale == null) {
      throw const SourceApiV1CodecException('locale.invalid');
    }
    if (!locales.add(locale)) {
      throw const SourceApiV1CodecException('locale.duplicate');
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
  _validateTaxonomyList(map['types'], _resolveType, 'filters.types');
  _validateTaxonomyList(map['statuses'], _resolveStatus, 'filters.statuses');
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
    if (resolved == null) continue;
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
  final map = _object(
    value,
    code,
    maxLength: allowed.length,
    tooManyCode: '$code.fields.invalid',
  );
  for (final key in map.keys) {
    if (!allowed.contains(key)) throw SourceApiV1CodecException('$code.fields.invalid');
  }
  for (final key in required) {
    if (!map.containsKey(key)) throw SourceApiV1CodecException('$code.fields.invalid');
  }
  return map;
}

Map<String, Object?> _object(
  Object? value,
  String code, {
  int maxLength = PluginProtocolLimits.maxCollectionLength,
  String? tooManyCode,
}) {
  if (value is! Map<Object?, Object?>) {
    throw SourceApiV1CodecException('$code.not_object');
  }
  if (value.length > maxLength) {
    throw SourceApiV1CodecException(tooManyCode ?? '$code.too_many');
  }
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
  if (!SourceApiV1Validation.isRemoteUri(value)) {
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

void _writeLocalizedText(
  _JsonObjectOutput parent,
  String key,
  LocalizedText value, {
  int valueBytes = _maxLocalizedValueBytes,
}) {
  final result = parent.addObject(key);
  final locales = <LocaleTag>{};
  var count = 0;
  for (final entry in value.values.entries) {
    if (count >= _maxLocales) {
      throw const SourceApiV1CodecException('localized_text.too_many_locales');
    }
    if (!locales.add(entry.key)) {
      throw const SourceApiV1CodecException('locale.duplicate');
    }
    count += 1;
    result.addScalar(
      entry.key.value,
      _boundedString(entry.value, valueBytes, 'localized_text.value'),
    );
  }
}

LocalizedText _decodeLocalizedText(Object? value, {int valueBytes = _maxLocalizedValueBytes}) {
  final map = _object(
    value,
    'localized_text',
    maxLength: _maxLocales,
    tooManyCode: 'localized_text.size.invalid',
  );
  if (map.isEmpty) {
    throw const SourceApiV1CodecException('localized_text.size.invalid');
  }
  final result = <LocaleTag, String>{};
  for (final entry in map.entries) {
    final locale = LocaleTag.tryParse(entry.key);
    if (locale == null) throw const SourceApiV1CodecException('locale.invalid');
    if (result.containsKey(locale)) {
      throw const SourceApiV1CodecException('locale.duplicate');
    }
    result[locale] = _boundedString(
      _string(entry.value, 'localized_text.value'),
      valueBytes,
      'localized_text.value',
    );
  }
  return LocalizedText(result);
}

void _writeCover(_JsonObjectOutput parent, String key, SourceCover? value) {
  if (value == null) {
    parent.addScalar(key, null);
    return;
  }
  final cover = parent.addObject(key);
  if (value.originalUrl != null) {
    cover.addScalar('originalUrl', _encodeUri(value.originalUrl!, 'cover.original'));
  }
  if (value.thumbnailUrl != null) {
    cover.addScalar('thumbnailUrl', _encodeUri(value.thumbnailUrl!, 'cover.thumbnail'));
  }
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

void _writePreview(_JsonObjectOutput result, SourceTitlePreview value) {
  result.addScalar('id', SourceApiV1Codec.encodeTitleId(value.id));
  _writeLocalizedText(result, 'title', value.title);
  _writeCover(result, 'cover', value.cover);
  result.addScalar('status', _encodeStatus(value.status));
}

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

void _writeHomeSection(_JsonObjectOutput result, SourceHomeSection value) {
  result.addScalar('id', _id(value.id, 'home.section.id'));
  _writeLocalizedText(result, 'title', value.title);
  result
    ..addScalar('kind', _encodeHomeKind(value.kind))
    ..addScalar('layout', _encodeHomeLayout(value.layout));
  final items = result.addList('items');
  final itemIds = <String>{};
  var itemCount = 0;
  for (final item in value.items) {
    if (itemCount >= _maxHomeSectionItems) {
      throw const SourceApiV1CodecException('home.items.too_many');
    }
    final id = _id(item.id.value, 'title.id');
    if (!itemIds.add(id)) {
      throw const SourceApiV1CodecException('home.items.duplicate');
    }
    itemCount += 1;
    _writePreview(items.addObject(), item);
  }
}

SourceHomeSection _decodeHomeSection(Object? value) {
  final map = _closed(
    value,
    const {'id', 'title', 'kind', 'layout', 'items'},
    const {'id', 'title', 'kind', 'layout', 'items'},
    'home.section',
  );
  final items = <SourceTitlePreview>[];
  final itemIds = <String>{};
  for (final item in _list(map['items'], 'home.items', _maxHomeSectionItems)) {
    final preview = _decodePreview(item);
    if (!itemIds.add(preview.id.value)) {
      throw const SourceApiV1CodecException('home.item.duplicate');
    }
    items.add(preview);
  }
  return SourceHomeSection(
    id: _id(_string(map['id'], 'home.section.id'), 'home.section.id'),
    title: _decodeLocalizedText(map['title']),
    kind: _decodeHomeKind(map['kind']),
    layout: _decodeHomeLayout(map['layout']),
    items: items,
  );
}

void _writeCanonicalFilters(
  _JsonObjectOutput parent,
  String key,
  SourceCanonicalFilters value,
) {
  final result = parent.addObject(key);
  _writeStrings(
    result.addList('types'),
    value.types.map((item) => item.id),
    maxLength: PluginProtocolLimits.maxCollectionLength,
    code: 'filters.types',
    unique: true,
  );
  _writeStrings(
    result.addList('statuses'),
    value.statuses.map((item) => item.id),
    maxLength: PluginProtocolLimits.maxCollectionLength,
    code: 'filters.statuses',
    unique: true,
  );
  _writeStrings(
    result.addList('genres'),
    value.genres.map((item) => item.id),
    maxLength: PluginProtocolLimits.maxCollectionLength,
    code: 'filters.genres',
    unique: true,
  );
  _writeStrings(
    result.addList('categories'),
    value.categories.map((item) => item.id),
    maxLength: PluginProtocolLimits.maxCollectionLength,
    code: 'filters.categories',
    unique: true,
  );
  if (value.rating != null) _writeNumberRange(result, 'rating', value.rating!);
  if (value.chapters != null) _writeIntRange(result, 'chapters', value.chapters!);
  if (value.year != null) _writeIntRange(result, 'year', value.year!);
}

SourceCanonicalFilters _decodeCanonicalFilters(Object? value) {
  final map = _closed(
    value,
    const {'types', 'statuses', 'genres', 'categories', 'rating', 'chapters', 'year'},
    const {'types', 'statuses', 'genres', 'categories'},
    'filters',
  );
  return SourceCanonicalFilters(
    types: _decodeTaxonomyList(map['types'], _resolveType, 'filters.types'),
    statuses: _decodeTaxonomyList(map['statuses'], _resolveStatus, 'filters.statuses'),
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

void _writeSort(_JsonObjectOutput parent, String key, SourceSortSelection value) {
  parent.addObject(key)
    ..addScalar('sort', _encodeSortValue(value.sort))
    ..addScalar('direction', _encodeSortDirection(value.direction));
}

SourceSortSelection _decodeSort(Object? value) {
  final map = _closed(value, const {'sort', 'direction'}, const {'sort', 'direction'}, 'sort');
  return SourceSortSelection(
    sort: _decodeSortValue(map['sort']),
    direction: _decodeSortDirection(map['direction']),
  );
}

void _writeCustomFilter(_JsonObjectOutput result, SourceCustomFilter value) {
  result.addScalar('id', _id(value.id, 'custom_filter.id'));
  _writeLocalizedText(result, 'label', value.label);
  result.addScalar('kind', _encodeCustomFilterKind(value.kind));
  final options = result.addList('options');
  final optionIds = <String>{};
  var optionCount = 0;
  for (final option in value.options) {
    if (optionCount >= _maxCustomFilterOptions) {
      throw const SourceApiV1CodecException('custom_filter.options.too_many');
    }
    final id = _id(option.id, 'custom_filter.option.id');
    if (!optionIds.add(id)) {
      throw const SourceApiV1CodecException('custom_filter.option.duplicate');
    }
    optionCount += 1;
    final encoded = options.addObject();
    // The localized label must retain its contract position after the id.
    // ignore: cascade_invocations
    encoded.addScalar('id', id);
    _writeLocalizedText(encoded, 'label', option.label);
  }
  if (value.min != null) result.addScalar('min', _finite(value.min!, 'custom_filter.min'));
  if (value.max != null) result.addScalar('max', _finite(value.max!, 'custom_filter.max'));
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

void _writeStrings(
  _JsonListOutput output,
  Iterable<String> values, {
  required int maxLength,
  required String code,
  required bool unique,
  int? maxBytes,
}) {
  final seen = unique ? <String>{} : null;
  var count = 0;
  // Explicit iteration is supported by the embedded interpreter profile.
  for (final value in values) {
    if (count >= maxLength) throw SourceApiV1CodecException('$code.too_many');
    if (seen != null && !seen.add(value)) {
      throw SourceApiV1CodecException('$code.duplicate');
    }
    count += 1;
    output.addScalar(
      maxBytes == null ? value : _boundedString(value, maxBytes, code),
    );
  }
}

void _writeIntRange(_JsonObjectOutput parent, String key, SourceIntRange value) {
  parent.addObject(key)
    ..addScalar('min', _safeInteger(value.min, 'range.min'))
    ..addScalar('max', _safeInteger(value.max, 'range.max'));
}

SourceIntRange _decodeIntRange(Object? value) {
  final map = _closed(value, const {'min', 'max'}, const {'min', 'max'}, 'int_range');
  return SourceIntRange(
    min: _requiredInteger(map['min'], 'range.min'),
    max: _requiredInteger(map['max'], 'range.max'),
  );
}

void _writeNumberRange(_JsonObjectOutput parent, String key, SourceNumberRange value) {
  parent.addObject(key)
    ..addScalar('min', _finite(value.min, 'range.min'))
    ..addScalar('max', _finite(value.max, 'range.max'));
}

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
    if (resolved == null) continue;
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

String _encodeStatus(TitleStatus value) => value.id;

TitleStatus _decodeStatus(Object? value) => _resolveStatus(_string(value, 'status'));

TitleStatus _resolveStatus(String value) => TitleStatus.fromId(value) ?? TitleStatus.unknown;

String _encodeType(TitleType value) => value.id;

TitleType _decodeType(Object? value) => _resolveType(_string(value, 'type'));

TitleType _resolveType(String value) => TitleType.fromId(value) ?? TitleType.other;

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

final class _ApiV1JsonOutput {
  _ApiV1JsonOutput(this.maxBytes);

  final int maxBytes;
  var _bytes = 0;
  var _nodes = 0;

  _JsonObjectOutput object() => _newObject(depth: 0, prefixBytes: 0);

  _JsonObjectOutput _newObject({required int depth, required int prefixBytes}) {
    _reserveContainer(depth: depth, prefixBytes: prefixBytes);
    return _JsonObjectOutput._(this, depth);
  }

  _JsonListOutput _newList({required int depth, required int prefixBytes}) {
    _reserveContainer(depth: depth, prefixBytes: prefixBytes);
    return _JsonListOutput._(this, depth);
  }

  void _reserveContainer({required int depth, required int prefixBytes}) {
    if (depth > PluginProtocolLimits.maxJsonDepth) {
      throw const SourceApiV1CodecException('json.too_deep');
    }
    _reserve(bytes: prefixBytes + 2, nodes: 1);
  }

  Object? _captureExisting({
    required Object? value,
    required int depth,
    required int prefixBytes,
    int? maxChildBytes,
  }) {
    final remaining = maxBytes - _bytes - prefixBytes;
    if (remaining <= 0) {
      throw const SourceApiV1CodecException('json.serialized_too_large');
    }
    final captured = _copyJson(
      value,
      maxChildBytes == null || remaining < maxChildBytes ? remaining : maxChildBytes,
    );
    final metrics = _measureJson(captured, remaining);
    if (depth + metrics.maxContainerDepth > PluginProtocolLimits.maxJsonDepth) {
      throw const SourceApiV1CodecException('json.too_deep');
    }
    _reserve(bytes: prefixBytes + metrics.serializedBytes, nodes: metrics.nodes);
    return captured;
  }

  int _fieldPrefix(int currentLength, String key) {
    if (currentLength >= PluginProtocolLimits.maxCollectionLength) {
      throw const SourceApiV1CodecException('json.collection_too_large');
    }
    return (currentLength == 0 ? 0 : 1) + _serializedBytes(key, maxBytes) + 1;
  }

  int _listPrefix(int currentLength) {
    if (currentLength >= PluginProtocolLimits.maxCollectionLength) {
      throw const SourceApiV1CodecException('json.collection_too_large');
    }
    return currentLength == 0 ? 0 : 1;
  }

  int _serializedBytes(Object? value, int limit) {
    try {
      return BoundedJsonCodec(maxBytes: limit, hardMaxBytes: limit).serializedBytes(value);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException('json.${error.code}');
    }
  }

  Object? _copyJson(Object? value, int limit) {
    try {
      return BoundedJsonCodec(maxBytes: limit, hardMaxBytes: limit).validateAndCopy(value);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException('json.${error.code}');
    }
  }

  ({int serializedBytes, int nodes, int maxContainerDepth}) _measureJson(
    Object? value,
    int limit,
  ) {
    try {
      return BoundedJsonCodec(maxBytes: limit, hardMaxBytes: limit).measure(value);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException('json.${error.code}');
    }
  }

  void _reserve({required int bytes, required int nodes}) {
    if (_bytes + bytes > maxBytes) {
      throw const SourceApiV1CodecException('json.serialized_too_large');
    }
    if (_nodes + nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const SourceApiV1CodecException('json.too_many_nodes');
    }
    _bytes += bytes;
    _nodes += nodes;
  }
}

final class _JsonObjectOutput {
  _JsonObjectOutput._(this._output, this._depth);

  final _ApiV1JsonOutput _output;
  final int _depth;
  final Map<String, Object?> value = <String, Object?>{};

  void addScalar(String key, Object? value) {
    if (value is List<Object?> || value is Map<Object?, Object?>) {
      throw StateError('Container values require an explicit output boundary.');
    }
    addExistingJson(key, value);
  }

  void addExistingJson(
    String key,
    Object? child, {
    void Function(Object? captured)? validate,
    int? maxChildBytes,
  }) {
    final prefix = _output._fieldPrefix(value.length, key);
    final captured = _output._captureExisting(
      value: child,
      depth: _depth + 1,
      prefixBytes: prefix,
      maxChildBytes: maxChildBytes,
    );
    validate?.call(captured);
    value[key] = captured;
  }

  _JsonObjectOutput addObject(String key) {
    final child = _output._newObject(
      depth: _depth + 1,
      prefixBytes: _output._fieldPrefix(value.length, key),
    );
    value[key] = child.value;
    return child;
  }

  _JsonListOutput addList(String key) {
    final child = _output._newList(
      depth: _depth + 1,
      prefixBytes: _output._fieldPrefix(value.length, key),
    );
    value[key] = child.value;
    return child;
  }
}

final class _JsonListOutput {
  _JsonListOutput._(this._output, this._depth);

  final _ApiV1JsonOutput _output;
  final int _depth;
  final List<Object?> value = <Object?>[];

  void addScalar(Object? child) {
    if (child is List<Object?> || child is Map<Object?, Object?>) {
      throw StateError('Container values require an explicit output boundary.');
    }
    final captured = _output._captureExisting(
      value: child,
      depth: _depth + 1,
      prefixBytes: _output._listPrefix(value.length),
    );
    value.add(captured);
  }

  _JsonObjectOutput addObject() {
    final child = _output._newObject(
      depth: _depth + 1,
      prefixBytes: _output._listPrefix(value.length),
    );
    value.add(child.value);
    return child;
  }
}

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
