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

  /// Encodes explicit typed selections without applying local defaults.
  static Map<String, Object?> encodeSearchRequest(SourceSearchRequest value) {
    _validateSearchRequestDto(value);
    final result = _ApiV1JsonOutput(maxRequestBytes).object();
    if (value.query != null) {
      result.addScalar(
        'query',
        _boundedString(value.query!, SourceApiV1Limits.maxSearchTextBytes, 'query'),
      );
    }
    final values = result.addObject('values');
    var count = 0;
    final fieldIds = <String>{};
    for (final entry in value.values.entries) {
      if (++count > SourceApiV1Limits.maxSelectedValues) {
        throw const SourceApiV1CodecException('values.too_many');
      }
      if (!fieldIds.add(entry.key)) throw const SourceApiV1CodecException('values.duplicate');
      _writeSearchValue(values.addObject(_id(entry.key, 'field.id')), entry.value);
    }
    if (value.sort != null) _writeSort(result, 'sort', value.sort!);
    if (value.continuation != null) {
      result.addExistingJson(
        'continuation',
        value.continuation,
        maxChildBytes: _maxContinuationBytes,
      );
    }
    return result.value;
  }

  /// Decodes the closed typed search request; obsolete filter shapes fail.
  static SourceSearchRequest decodeSearchRequest(Object? value) {
    _validateSearchRequestJson(value);
    _validatedJson(value, maxRequestBytes);
    final map = _object(value, 'search_request');
    final values = _object(map['values'], 'values', maxLength: SourceApiV1Limits.maxSelectedValues);
    return SourceSearchRequest(
      query: _optionalString(map['query'], SourceApiV1Limits.maxSearchTextBytes, 'query'),
      values: {for (final entry in values.entries) entry.key: _decodeSearchValue(entry.value)},
      sort: map['sort'] == null ? null : _decodeSort(map['sort']),
      continuation: map['continuation'],
    );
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

  /// Encodes ordered local search declarations under aggregate semantic limits.
  static Map<String, Object?> encodeSearchSchema(SourceSearchSchema value) {
    final result = _ApiV1JsonOutput(maxResultBytes).object();
    final sections = result.addList('sections');
    final sectionIds = <String>{};
    final fieldIds = <String>{};
    for (final section in value.sections) {
      if (sectionIds.length >= SourceApiV1Limits.maxSearchSections || !sectionIds.add(section.id)) {
        throw const SourceApiV1CodecException('sections.invalid');
      }
      final encoded = sections.addObject()..addScalar('id', _id(section.id, 'section.id'));
      _writeLocalizedText(encoded, 'label', section.label);
      encoded.addScalar('kind', section.kind.name);
      final fields = encoded.addList('fields');
      for (final field in section.fields) {
        if (fieldIds.length >= SourceApiV1Limits.maxSearchFields || !fieldIds.add(field.id)) {
          throw const SourceApiV1CodecException('fields.invalid');
        }
        _writeSearchField(fields.addObject(), field);
      }
    }
    final sorts = result.addList('sorts');
    final sortIds = <String>{};
    for (final sort in value.sorts) {
      if (sortIds.length >= SourceApiV1Limits.maxSearchSorts || !sortIds.add(sort.id)) {
        throw const SourceApiV1CodecException('sorts.invalid');
      }
      final encoded = sorts.addObject()..addScalar('id', _id(sort.id, 'sort.id'));
      _writeLocalizedText(encoded, 'label', sort.label);
      final directions = encoded.addList('directions');
      _writeStrings(
        directions,
        sort.directions.map(_encodeSortDirection),
        maxLength: 2,
        code: 'sort.directions',
        unique: true,
      );
      if (directions.value.isEmpty) throw const SourceApiV1CodecException('directions.empty');
    }
    return result.value;
  }

  /// Decodes exact ordered declarations and validates all typed defaults.
  static SourceSearchSchema decodeSearchSchema(Object? value) {
    _validateSearchSchemaJson(value);
    _validatedJson(value, maxResultBytes);
    final map = _object(value, 'search_schema');
    return SourceSearchSchema(
      sections: [
        for (final item in _list(map['sections'], 'sections', SourceApiV1Limits.maxSearchSections))
          _decodeSearchSection(item),
      ],
      sorts: [
        for (final item in _list(map['sorts'], 'sorts', SourceApiV1Limits.maxSearchSorts))
          _decodeSortDefinition(item),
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
  if (value.query != null) {
    _boundedString(value.query!, SourceApiV1Limits.maxSearchTextBytes, 'query');
  }
  if (value.values.length > SourceApiV1Limits.maxSelectedValues) {
    throw const SourceApiV1CodecException('values.too_many');
  }
  if (value.continuation != null) _validatedJson(value.continuation, _maxContinuationBytes);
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

void _validateUniqueDto<T>(List<T> values, int maxLength, String code) {
  if (values.length > maxLength) {
    throw SourceApiV1CodecException('$code.too_many');
  }
  final seen = <T>{};
  for (final value in values) {
    if (!seen.add(value)) throw SourceApiV1CodecException('$code.duplicate');
  }
}

const int _maxUrlBytes = SourceApiV1Limits.maxUrlBytes;
const int _maxLocales = SourceApiV1Limits.maxLocales;
const int _maxLocalizedValueBytes = SourceApiV1Limits.maxLocalizedValueBytes;
const int _maxDescriptionBytes = SourceApiV1Limits.maxDescriptionBytes;
const int _maxSearchItems = SourceApiV1Limits.maxSearchItems;
const int _maxHomeSections = SourceApiV1Limits.maxHomeSections;
const int _maxHomeSectionItems = SourceApiV1Limits.maxHomeSectionItems;
const int _maxAlternativeNames = SourceApiV1Limits.maxAlternativeNames;
const int _maxAuthors = SourceApiV1Limits.maxAuthors;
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
  var capturedFields = 0;
  final capturedChoices = <String, int>{};
  try {
    return BoundedJsonCodec(
      maxBytes: maxBytes,
      hardMaxBytes: maxBytes,
    ).validateAndCopyMutable(
      value,
      validateContainer: (List<Object?> path, int length) {
        final limit = _canonicalCollectionLimit(method, path, isResult: isResult);
        if (limit != null && length > limit.$1) throw SourceApiV1CodecException(limit.$2);
        if (method == 'getSearchSchema' &&
            path.length == 3 &&
            path[0] == 'sections' &&
            path[2] == 'fields') {
          capturedFields += length;
          if (capturedFields > SourceApiV1Limits.maxSearchFields) {
            throw const SourceApiV1CodecException('fields.too_many');
          }
        }
        if (_isChoiceSetPath(method, path, isResult: isResult)) {
          final parent = path.take(path.length - 1).join('/');
          final combined = (capturedChoices[parent] ?? 0) + length;
          if (combined > SourceApiV1Limits.maxChoiceSelections) {
            throw const SourceApiV1CodecException('choices.too_many');
          }
          capturedChoices[parent] = combined;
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

/// Matches structural positions only: local IDs never acquire transport meaning.
bool _pathMatches(List<Object?> path, List<Object?> shape) {
  if (path.length != shape.length) return false;
  for (var index = 0; index < shape.length; index++) {
    final expected = shape[index];
    if (expected == null) {
      if (path[index] is! String) return false;
    } else if (expected is int) {
      if (path[index] is! int) return false;
    } else if (path[index] != expected) {
      return false;
    }
  }
  return true;
}

bool _isChoiceSetPath(String method, List<Object?> path, {required bool isResult}) =>
    method == 'search' &&
        !isResult &&
        (_pathMatches(path, const ['values', null, 'included']) ||
            _pathMatches(path, const ['values', null, 'excluded'])) ||
    method == 'getSearchSchema' &&
        isResult &&
        (_pathMatches(path, const ['sections', 0, 'fields', 0, 'defaultValue', 'included']) ||
            _pathMatches(path, const ['sections', 0, 'fields', 0, 'defaultValue', 'excluded']));

/// Supplies preallocation ceilings only at exact method/direction wire paths.
(int, String)? _canonicalCollectionLimit(
  String method,
  List<Object?> path, {
  required bool isResult,
}) {
  if (path.isEmpty) {
    return switch (method) {
      'search' => (isResult ? 2 : 4, 'search.fields.invalid'),
      'getSearchSchema' => (2, 'search_schema.fields.invalid'),
      'getTitle' => (17, 'title_details.fields.invalid'),
      'getHome' => (1, 'home.fields.invalid'),
      _ => null,
    };
  }
  if (method == 'search' && !isResult) {
    if (_pathMatches(path, const ['values'])) {
      return (SourceApiV1Limits.maxSelectedValues, 'values.too_many');
    }
    if (_pathMatches(path, const ['values', null])) return (3, 'value.fields.invalid');
    if (_pathMatches(path, const ['sort'])) return (2, 'object.fields.invalid');
  }
  if (_isChoiceSetPath(method, path, isResult: isResult)) {
    return (SourceApiV1Limits.maxChoiceSelections, 'choices.too_many');
  }
  if (!isResult) return null;
  if (method == 'getSearchSchema') {
    if (_pathMatches(path, const ['sections'])) {
      return (SourceApiV1Limits.maxSearchSections, 'sections.too_many');
    }
    if (_pathMatches(path, const ['sections', 0])) return (4, 'section.fields.invalid');
    if (_pathMatches(path, const ['sections', 0, 'label'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields'])) {
      return (SourceApiV1Limits.maxSearchFields, 'fields.too_many');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields', 0])) return (9, 'field.fields.invalid');
    if (_pathMatches(path, const ['sections', 0, 'fields', 0, 'label'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields', 0, 'options'])) {
      return (SourceApiV1Limits.maxChoiceOptions, 'options.too_many');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields', 0, 'options', 0])) {
      return (2, 'option.fields.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields', 0, 'options', 0, 'label'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields', 0, 'options', 0, 'canonical'])) {
      return (2, 'object.fields.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'fields', 0, 'defaultValue'])) {
      return (3, 'value.fields.invalid');
    }
    if (_pathMatches(path, const ['sorts'])) {
      return (SourceApiV1Limits.maxSearchSorts, 'sorts.too_many');
    }
    if (_pathMatches(path, const ['sorts', 0])) return (3, 'sort.fields.invalid');
    if (_pathMatches(path, const ['sorts', 0, 'label'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['sorts', 0, 'directions'])) return (2, 'directions.too_many');
  }
  if (method == 'search') {
    if (_pathMatches(path, const ['items'])) return (_maxSearchItems, 'items.too_many');
    if (_pathMatches(path, const ['items', 0])) return (4, 'preview.fields.invalid');
    if (_pathMatches(path, const ['items', 0, 'title'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['items', 0, 'cover'])) return (2, 'object.fields.invalid');
  }
  if (method == 'getHome') {
    if (_pathMatches(path, const ['sections'])) return (_maxHomeSections, 'sections.too_many');
    if (_pathMatches(path, const ['sections', 0])) return (5, 'section.fields.invalid');
    if (_pathMatches(path, const ['sections', 0, 'title'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'items'])) {
      return (_maxHomeSectionItems, 'items.too_many');
    }
    if (_pathMatches(path, const ['sections', 0, 'items', 0])) return (4, 'preview.fields.invalid');
    if (_pathMatches(path, const ['sections', 0, 'items', 0, 'title'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['sections', 0, 'items', 0, 'cover'])) {
      return (2, 'object.fields.invalid');
    }
  }
  if (method == 'getTitle') {
    if (_pathMatches(path, const ['altNames'])) return (_maxLocales, 'alt_names.too_many_locales');
    if (_pathMatches(path, const ['altNames', null])) {
      return (_maxAlternativeNames, 'alt_names.too_many');
    }
    if (_pathMatches(path, const ['authors'])) return (_maxAuthors, 'authors.too_many');
    if (_pathMatches(path, const ['title']) || _pathMatches(path, const ['description'])) {
      return (_maxLocales, 'localized_text.size.invalid');
    }
    if (_pathMatches(path, const ['cover'])) return (2, 'object.fields.invalid');
  }
  return null;
}

void _normalizeCanonicalMethodResult(String method, Object? value) {
  switch (method) {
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
    const {'query', 'values', 'sort', 'continuation'},
    const {'values'},
    'search_request',
  );
  _optionalString(map['query'], SourceApiV1Limits.maxSearchTextBytes, 'query');
  final values = _object(map['values'], 'values', maxLength: SourceApiV1Limits.maxSelectedValues);
  var count = 0;
  for (final entry in values.entries) {
    if (++count > SourceApiV1Limits.maxSelectedValues) {
      throw const SourceApiV1CodecException('values.too_many');
    }
    _id(entry.key, 'field.id');
    _validateSearchValueJson(entry.value);
  }
  if (map['sort'] != null) _validateSortJson(map['sort']);
  if (map['continuation'] != null) _validatedJson(map['continuation'], _maxContinuationBytes);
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
    const {'sections', 'sorts'},
    const {'sections', 'sorts'},
    'search_schema',
  );
  final sectionIds = <String>{};
  final fieldIds = <String>{};
  for (final item in _list(map['sections'], 'sections', SourceApiV1Limits.maxSearchSections)) {
    final section = _closed(
      item,
      const {'id', 'label', 'kind', 'fields'},
      const {'id', 'label', 'kind', 'fields'},
      'section',
    );
    final id = _id(_string(section['id'], 'section.id'), 'section.id');
    if (sectionIds.length >= SourceApiV1Limits.maxSearchSections || !sectionIds.add(id)) {
      throw const SourceApiV1CodecException('sections.invalid');
    }
    _validateLocalizedTextJson(section['label']);
    _decodeSectionKind(section['kind']);
    for (final field in _list(section['fields'], 'fields', SourceApiV1Limits.maxSearchFields)) {
      if (fieldIds.length >= SourceApiV1Limits.maxSearchFields) {
        throw const SourceApiV1CodecException('fields.too_many');
      }
      final fieldId = _validateSearchFieldJson(field);
      if (!fieldIds.add(fieldId)) throw const SourceApiV1CodecException('fields.duplicate');
    }
  }
  final sortIds = <String>{};
  for (final item in _list(map['sorts'], 'sorts', SourceApiV1Limits.maxSearchSorts)) {
    final sort = _closed(
      item,
      const {'id', 'label', 'directions'},
      const {'id', 'label', 'directions'},
      'sort_definition',
    );
    final id = _id(_string(sort['id'], 'sort.id'), 'sort.id');
    if (sortIds.length >= SourceApiV1Limits.maxSearchSorts || !sortIds.add(id)) {
      throw const SourceApiV1CodecException('sorts.invalid');
    }
    _validateLocalizedTextJson(sort['label']);
    final directions = _list(sort['directions'], 'directions', 2);
    if (directions.isEmpty) throw const SourceApiV1CodecException('directions.empty');
    _validateEnumList(directions, _decodeSortDirection, 'directions');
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

void _validateSortJson(Object? value) {
  final map = _closed(value, const {'id', 'direction'}, const {'id', 'direction'}, 'sort');
  _id(_string(map['id'], 'sort.id'), 'sort.id');
  _decodeSortDirection(map['direction']);
}

num _searchNumericJson(Object? value, String code) {
  if (value is! num || !SourceApiV1Validation.isSearchNumber(value)) {
    throw SourceApiV1CodecException(value is int ? '$code.invalid' : code);
  }
  return value;
}

String _validateSearchValueJson(Object? value) {
  final raw = _object(value, 'value', maxLength: 3);
  final kind = _string(raw['kind'], 'value.kind');
  final keys = switch (kind) {
    'text' || 'number' || 'boolean' => const {'kind', 'value'},
    'singleChoice' => const {'kind', 'optionId'},
    'multiChoice' => const {'kind', 'included', 'excluded'},
    'range' => const {'kind', 'min', 'max'},
    _ => throw const SourceApiV1CodecException('value.kind.unknown'),
  };
  final map = _closed(value, keys, keys, 'value');
  switch (kind) {
    case 'text':
      final text = _string(map['value'], 'value.text');
      if (!SourceApiV1Validation.isBoundedText(text, SourceApiV1Limits.maxSearchTextBytes)) {
        throw const SourceApiV1CodecException('value.text.too_large');
      }
    case 'number':
      _searchNumericJson(map['value'], 'value.number');
    case 'boolean':
      if (map['value'] is! bool) throw const SourceApiV1CodecException('value.boolean');
    case 'singleChoice':
      _id(_string(map['optionId'], 'option.id'), 'option.id');
    case 'multiChoice':
      final included = _list(map['included'], 'included', SourceApiV1Limits.maxChoiceSelections);
      final excluded = _list(map['excluded'], 'excluded', SourceApiV1Limits.maxChoiceSelections);
      if (included.length + excluded.length > SourceApiV1Limits.maxChoiceSelections) {
        throw const SourceApiV1CodecException('choices.too_many');
      }
      final ids = <String>{};
      for (final collection in [included, excluded]) {
        for (final item in collection) {
          if (ids.length >= SourceApiV1Limits.maxChoiceSelections) {
            throw const SourceApiV1CodecException('choices.too_many');
          }
          if (!ids.add(_id(_string(item, 'option.id'), 'option.id'))) {
            throw const SourceApiV1CodecException('choices.duplicate_or_intersecting');
          }
        }
      }
    case 'range':
      final min = _searchNumericJson(map['min'], 'range.min');
      final max = _searchNumericJson(map['max'], 'range.max');
      if (!SourceApiV1Validation.areOrderedBounds(min, max)) {
        throw const SourceApiV1CodecException('range.order.invalid');
      }
  }
  return kind;
}

String _canonicalFamily(CanonicalOptionReference value) => switch (value) {
  GenreOptionReference() => 'genre',
  CategoryOptionReference() => 'category',
  StatusOptionReference() => 'status',
  TypeOptionReference() => 'type',
};

String _canonicalId(CanonicalOptionReference value) => switch (value) {
  GenreOptionReference() => value.value.id,
  CategoryOptionReference() => value.value.id,
  StatusOptionReference() => value.value.id,
  TypeOptionReference() => value.value.id,
};

void _validateCanonicalReferenceJson(Object? value) {
  final map = _closed(value, const {'family', 'id'}, const {'family', 'id'}, 'canonical');
  final id = _id(_string(map['id'], 'canonical.id'), 'canonical.id');
  final known = switch (_string(map['family'], 'canonical.family')) {
    'genre' => TitleGenre.fromId(id) != null,
    'category' => TitleCategory.fromId(id) != null,
    'status' => TitleStatus.fromId(id) != null,
    'type' => TitleType.fromId(id) != null,
    _ => false,
  };
  if (!known) throw const SourceApiV1CodecException('canonical.unknown');
}

String _validateSearchFieldJson(Object? value) {
  final raw = _object(value, 'field', maxLength: 9);
  final kind = _string(raw['kind'], 'field.kind');
  final allowed = switch (kind) {
    'text' || 'boolean' => const {'id', 'label', 'kind', 'defaultValue'},
    'number' || 'range' => const {'id', 'label', 'kind', 'min', 'max', 'defaultValue'},
    'singleChoice' => const {'id', 'label', 'kind', 'options', 'defaultValue'},
    'multiChoice' => const {
      'id',
      'label',
      'kind',
      'options',
      'positiveMode',
      'allowExclusion',
      'defaultValue',
    },
    _ => throw const SourceApiV1CodecException('field.kind.unknown'),
  };
  final requiredKeys = switch (kind) {
    'singleChoice' => const {'id', 'label', 'kind', 'options'},
    'multiChoice' => const {'id', 'label', 'kind', 'options', 'positiveMode'},
    _ => const {'id', 'label', 'kind'},
  };
  final map = _closed(value, allowed, requiredKeys, 'field');
  final id = _id(_string(map['id'], 'field.id'), 'field.id');
  _validateLocalizedTextJson(map['label']);
  final min = map['min'] == null ? null : _searchNumericJson(map['min'], 'field.min');
  final max = map['max'] == null ? null : _searchNumericJson(map['max'], 'field.max');
  if (!SourceApiV1Validation.areOrderedBounds(min, max)) {
    throw const SourceApiV1CodecException('field.bounds.invalid');
  }
  final optionIds = <String>{};
  if (kind == 'singleChoice' || kind == 'multiChoice') {
    final options = _list(map['options'], 'options', SourceApiV1Limits.maxChoiceOptions);
    if (options.isEmpty) throw const SourceApiV1CodecException('options.empty');
    for (final item in options) {
      if (optionIds.length >= SourceApiV1Limits.maxChoiceOptions) {
        throw const SourceApiV1CodecException('options.too_many');
      }
      final option = _closed(item, const {'id', 'label', 'canonical'}, const {'id'}, 'option');
      final optionId = _id(_string(option['id'], 'option.id'), 'option.id');
      if (!optionIds.add(optionId)) throw const SourceApiV1CodecException('options.duplicate');
      if (option.containsKey('label') == option.containsKey('canonical')) {
        throw const SourceApiV1CodecException('option.label_owner.invalid');
      }
      if (option.containsKey('label')) {
        _validateLocalizedTextJson(option['label']);
      } else {
        _validateCanonicalReferenceJson(option['canonical']);
      }
    }
  }
  if (kind == 'multiChoice') {
    _decodePositiveMode(map['positiveMode']);
    if (map.containsKey('allowExclusion') && map['allowExclusion'] is! bool) {
      throw const SourceApiV1CodecException('field.exclusion.invalid');
    }
  }
  if (map.containsKey('defaultValue')) {
    final defaultKind = _validateSearchValueJson(map['defaultValue']);
    if (defaultKind != kind) throw const SourceApiV1CodecException('default.type.invalid');
    final selected = _object(map['defaultValue'], 'default');
    if (kind == 'number') _checkJsonBounds(selected['value'], min, max);
    if (kind == 'range') {
      _checkJsonBounds(selected['min'], min, max);
      _checkJsonBounds(selected['max'], min, max);
    }
    if (kind == 'singleChoice' && !optionIds.contains(selected['optionId'])) {
      throw const SourceApiV1CodecException('default.option.unknown');
    }
    if (kind == 'multiChoice') {
      final included = selected['included']! as List<Object?>;
      final excluded = selected['excluded']! as List<Object?>;
      if (map['allowExclusion'] != true && excluded.isNotEmpty) {
        throw const SourceApiV1CodecException('default.exclusion.disabled');
      }
      for (final collection in [included, excluded]) {
        for (final optionId in collection) {
          if (!optionIds.contains(optionId)) {
            throw const SourceApiV1CodecException('default.option.unknown');
          }
        }
      }
    }
  }
  return id;
}

void _checkJsonBounds(Object? value, num? min, num? max) {
  final number = _searchNumericJson(value, 'number.invalid');
  if (!SourceApiV1Validation.isWithinBounds(number, min, max)) {
    throw const SourceApiV1CodecException('default.bounds.invalid');
  }
}

SearchSectionKind _decodeSectionKind(Object? value) => switch (_string(value, 'section.kind')) {
  'basic' => SearchSectionKind.basic,
  'advanced' => SearchSectionKind.advanced,
  _ => throw const SourceApiV1CodecException('section.kind.unknown'),
};

PositiveMatchMode _decodePositiveMode(Object? value) => switch (_string(value, 'positiveMode')) {
  'any' => PositiveMatchMode.any,
  'all' => PositiveMatchMode.all,
  _ => throw const SourceApiV1CodecException('positiveMode.unknown'),
};

SearchValue _decodeSearchValue(Object? value) {
  final kind = _validateSearchValueJson(value);
  final map = _object(value, 'value');
  return switch (kind) {
    'text' => TextValue(map['value']! as String),
    'number' => NumberValue(map['value']! as num),
    'boolean' => BooleanValue(map['value']! as bool),
    'singleChoice' => SingleChoiceValue(map['optionId']! as String),
    'multiChoice' => MultiChoiceValue(
      included: [for (final id in map['included']! as List<Object?>) id! as String],
      excluded: [for (final id in map['excluded']! as List<Object?>) id! as String],
    ),
    'range' => RangeValue(min: map['min']! as num, max: map['max']! as num),
    _ => throw const SourceApiV1CodecException('value.kind.unknown'),
  };
}

void _writeSearchValue(_JsonObjectOutput result, SearchValue value) {
  switch (value) {
    case TextValue():
      if (!SourceApiV1Validation.isBoundedText(value.value, SourceApiV1Limits.maxSearchTextBytes)) {
        throw const SourceApiV1CodecException('value.text.too_large');
      }
      result
        ..addScalar('kind', 'text')
        ..addScalar('value', value.value);
    case NumberValue():
      result
        ..addScalar('kind', 'number')
        ..addScalar('value', _searchNumericJson(value.value, 'value.number'));
    case BooleanValue():
      result
        ..addScalar('kind', 'boolean')
        ..addScalar('value', value.value);
    case SingleChoiceValue():
      result
        ..addScalar('kind', 'singleChoice')
        ..addScalar('optionId', _id(value.optionId, 'option.id'));
    case MultiChoiceValue():
      result.addScalar('kind', 'multiChoice');
      if (value.included.length + value.excluded.length > SourceApiV1Limits.maxChoiceSelections) {
        throw const SourceApiV1CodecException('choices.too_many');
      }
      final included = result.addList('included');
      final excluded = result.addList('excluded');
      final ids = <String>{};
      for (final pair in [(value.included, included), (value.excluded, excluded)]) {
        for (final id in pair.$1) {
          if (ids.length >= SourceApiV1Limits.maxChoiceSelections) {
            throw const SourceApiV1CodecException('choices.too_many');
          }
          if (!ids.add(_id(id, 'option.id'))) {
            throw const SourceApiV1CodecException('choices.duplicate_or_intersecting');
          }
          pair.$2.addScalar(id);
        }
      }
    case RangeValue():
      final min = _searchNumericJson(value.min, 'range.min');
      final max = _searchNumericJson(value.max, 'range.max');
      if (!SourceApiV1Validation.areOrderedBounds(min, max)) {
        throw const SourceApiV1CodecException('range.order.invalid');
      }
      result
        ..addScalar('kind', 'range')
        ..addScalar('min', min)
        ..addScalar('max', max);
  }
}

String _fieldKind(SearchField field) => switch (field) {
  TextField() => 'text',
  NumberField() => 'number',
  BooleanField() => 'boolean',
  SingleChoiceField() => 'singleChoice',
  MultiChoiceField() => 'multiChoice',
  RangeField() => 'range',
};

void _writeSearchField(_JsonObjectOutput result, SearchField field) {
  result.addScalar('id', _id(field.id, 'field.id'));
  _writeLocalizedText(result, 'label', field.label);
  result.addScalar('kind', _fieldKind(field));
  num? min;
  num? max;
  List<ChoiceOption>? options;
  switch (field) {
    case NumberField():
      min = field.min;
      max = field.max;
    case RangeField():
      min = field.min;
      max = field.max;
    case SingleChoiceField():
      options = field.options;
    case MultiChoiceField():
      options = field.options;
      result
        ..addScalar('positiveMode', field.positiveMode.name)
        ..addScalar('allowExclusion', field.allowExclusion);
    case TextField() || BooleanField():
      break;
  }
  if (min != null) result.addScalar('min', _searchNumericJson(min, 'field.min'));
  if (max != null) result.addScalar('max', _searchNumericJson(max, 'field.max'));
  if (options != null) {
    if (options.isEmpty) throw const SourceApiV1CodecException('options.empty');
    final encoded = result.addList('options');
    final ids = <String>{};
    for (final option in options) {
      if (ids.length >= SourceApiV1Limits.maxChoiceOptions) {
        throw const SourceApiV1CodecException('options.too_many');
      }
      if (!ids.add(_id(option.id, 'option.id'))) {
        throw const SourceApiV1CodecException('options.duplicate');
      }
      final item = encoded.addObject()..addScalar('id', option.id);
      if (option.label != null) {
        _writeLocalizedText(item, 'label', option.label!);
      } else {
        final reference = option.canonical!;
        item.addObject('canonical')
          ..addScalar('family', _canonicalFamily(reference))
          ..addScalar('id', _canonicalId(reference));
      }
    }
    if (ids.isEmpty) throw const SourceApiV1CodecException('options.empty');
  }
  if (field.defaultValue != null) {
    _writeSearchValue(result.addObject('defaultValue'), field.defaultValue!);
  }
}

ChoiceOption _decodeChoiceOption(Object? value) {
  final map = _object(value, 'option');
  final id = map['id']! as String;
  if (map.containsKey('label')) {
    return ChoiceOption.local(id: id, label: _decodeLocalizedText(map['label']));
  }
  final reference = _object(map['canonical'], 'canonical');
  final canonicalId = reference['id']! as String;
  return switch (reference['family']) {
    'genre' => ChoiceOption.genre(id: id, value: TitleGenre.fromId(canonicalId)!),
    'category' => ChoiceOption.category(id: id, value: TitleCategory.fromId(canonicalId)!),
    'status' => ChoiceOption.status(id: id, value: TitleStatus.fromId(canonicalId)!),
    'type' => ChoiceOption.type(id: id, value: TitleType.fromId(canonicalId)!),
    _ => throw const SourceApiV1CodecException('canonical.unknown'),
  };
}

SearchField _decodeSearchField(Object? value) {
  _validateSearchFieldJson(value);
  final map = _object(value, 'field');
  final id = map['id']! as String;
  final label = _decodeLocalizedText(map['label']);
  final defaultValue = map['defaultValue'] == null ? null : _decodeSearchValue(map['defaultValue']);
  return switch (map['kind']) {
    'text' => TextField(id: id, label: label, defaultValue: defaultValue as TextValue?),
    'number' => NumberField(
      id: id,
      label: label,
      min: map['min'] as num?,
      max: map['max'] as num?,
      defaultValue: defaultValue as NumberValue?,
    ),
    'boolean' => BooleanField(id: id, label: label, defaultValue: defaultValue as BooleanValue?),
    'singleChoice' => SingleChoiceField(
      id: id,
      label: label,
      options: [for (final option in map['options']! as List<Object?>) _decodeChoiceOption(option)],
      defaultValue: defaultValue as SingleChoiceValue?,
    ),
    'multiChoice' => MultiChoiceField(
      id: id,
      label: label,
      options: [for (final option in map['options']! as List<Object?>) _decodeChoiceOption(option)],
      positiveMode: _decodePositiveMode(map['positiveMode']),
      allowExclusion: map['allowExclusion'] == true,
      defaultValue: defaultValue as MultiChoiceValue?,
    ),
    'range' => RangeField(
      id: id,
      label: label,
      min: map['min'] as num?,
      max: map['max'] as num?,
      defaultValue: defaultValue as RangeValue?,
    ),
    _ => throw const SourceApiV1CodecException('field.kind.unknown'),
  };
}

SearchSection _decodeSearchSection(Object? value) {
  final map = _object(value, 'section');
  return SearchSection(
    id: map['id']! as String,
    label: _decodeLocalizedText(map['label']),
    kind: _decodeSectionKind(map['kind']),
    fields: [for (final field in map['fields']! as List<Object?>) _decodeSearchField(field)],
  );
}

SortDefinition _decodeSortDefinition(Object? value) {
  final map = _object(value, 'sort_definition');
  return SortDefinition(
    id: map['id']! as String,
    label: _decodeLocalizedText(map['label']),
    directions: [
      for (final direction in map['directions']! as List<Object?>) _decodeSortDirection(direction),
    ],
  );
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
  if (!SourceApiV1Validation.isBoundedText(value, maxBytes, allowEmpty: false)) {
    throw SourceApiV1CodecException('$code.invalid');
  }
  return value;
}

String? _optionalString(Object? value, int maxBytes, String code) {
  return value == null ? null : _boundedString(_string(value, code), maxBytes, code);
}

String _id(String value, String code) {
  if (!SourceApiV1Validation.isSearchId(value)) throw SourceApiV1CodecException('$code.invalid');
  return value;
}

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

void _writeSort(_JsonObjectOutput parent, String key, SourceSortSelection value) {
  parent.addObject(key)
    ..addScalar('id', _id(value.id, 'sort.id'))
    ..addScalar('direction', _encodeSortDirection(value.direction));
}

SourceSortSelection _decodeSort(Object? value) {
  _validateSortJson(value);
  final map = _object(value, 'sort');
  return SourceSortSelection(
    id: map['id']! as String,
    direction: _decodeSortDirection(map['direction']),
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

  void _reserveScalar({
    required Object? value,
    required int depth,
    required int prefixBytes,
  }) {
    final remaining = maxBytes - _bytes - prefixBytes;
    if (remaining <= 0) {
      throw const SourceApiV1CodecException('json.serialized_too_large');
    }
    final bytes = _serializedBytes(value, remaining);
    // Scalars have no container: the capture metric's maxContainerDepth is -1.
    if (depth - 1 > PluginProtocolLimits.maxJsonDepth) {
      throw const SourceApiV1CodecException('json.too_deep');
    }
    _reserve(bytes: prefixBytes + bytes, nodes: 1);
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
    _output._reserveScalar(
      value: value,
      depth: _depth + 1,
      prefixBytes: _output._fieldPrefix(this.value.length, key),
    );
    this.value[key] = value;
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
    _output._reserveScalar(
      value: child,
      depth: _depth + 1,
      prefixBytes: _output._listPrefix(value.length),
    );
    value.add(child);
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
