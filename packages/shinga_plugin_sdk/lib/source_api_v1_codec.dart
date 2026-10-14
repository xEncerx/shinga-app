import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/generated/source_provider_contract.dart';
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';
import 'package:shinga_plugin_sdk/src/source_models.dart';
import 'package:shinga_plugin_sdk/src/taxonomy.dart';

export 'package:shinga_plugin_sdk/src/generated/source_provider_contract.dart';

/// Reports a safe exact Plugin API-v1 value violation.
final class SourceApiV1CodecException extends FormatException {
  /// Creates a stable failure identified by [code].
  const SourceApiV1CodecException(this.code) : super(code);

  /// The stable API-v1 rejection reason.
  final String code;
}

/// Frozen method, DTO, enum, and aggregate JSON authority for Plugin API v1.
///
/// Full request/result payloads share the invocation's 10000-node and
/// container-depth 31 ceilings; opaque child values retain their own JSON limits.
abstract final class SourceApiV1Codec {
  /// Exact API-v1 method names in contract order.
  static final List<String> methodNames = List.unmodifiable(
    SourceProviderMethod.values.map((method) => method.id),
  );

  /// The retained canonical API input ceiling, independent of private framing.
  static const int maxRequestBytes = SourceApiV1Limits.maxRequestBytes;

  /// The retained canonical API output ceiling, independent of private framing.
  static const int maxResultBytes = SourceApiV1Limits.maxResultBytes;

  /// Captures one immutable canonical graph for worker admission.
  static Object? canonicalizeMethodParams(String method, Object? value) =>
      _SourceValueReader(maxRequestBytes).read(_method(method).parameterKind, value);

  /// Validates and canonicalizes an exact method result.
  static Object? canonicalizeMethodResult(String method, Object? value) =>
      _SourceValueReader(maxResultBytes).read(_method(method).resultKind, value);

  /// Decodes exact method parameters to author-facing values.
  static Object? decodeMethodParams(String method, Object? value) =>
      _decodeContractValue(_method(method).parameterKind, value);

  /// Encodes author-facing exact method parameters.
  static Object? encodeMethodParams(String method, Object? value) =>
      _encodeContractValue(_method(method).parameterKind, value, 'method.params.type');

  /// Decodes an exact method result to author-facing values.
  static Object? decodeMethodResult(String method, Object? value) =>
      _decodeContractValue(_method(method).resultKind, value);

  /// Encodes an author-facing exact method result.
  static Object? encodeMethodResult(String method, Object? value) =>
      _encodeContractValue(_method(method).resultKind, value, 'method.result.type');

  /// Encodes a provider-local title identifier.
  static String encodeTitleId(SourceTitleId value) => _titleId(value.value);

  /// Decodes a provider-local title identifier.
  static SourceTitleId decodeTitleId(Object? value) {
    return SourceTitleId(_titleId(_string(value, 'title.id')));
  }

  /// Encodes explicit typed selections without applying local defaults.
  static Map<String, Object?> encodeSearchRequest(SourceSearchRequest value) {
    final result = _ApiV1JsonOutput(maxRequestBytes).object();
    if (value.query != null) {
      result.addScalar('query', value.query);
    }
    final values = result.addObject('values');
    for (final entry in value.values.entries) {
      _writeSearchValue(values.addObject(entry.key), entry.value);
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
    final map =
        _SourceValueReader(maxRequestBytes).read(
              SourceProviderValueKind.searchRequest,
              value,
            )!
            as Map<String, Object?>;
    final values = map['values']! as Map<String, Object?>;
    return SourceSearchRequest(
      query: map['query'] as String?,
      values: {for (final entry in values.entries) entry.key: _decodeSearchValue(entry.value)},
      sort: map['sort'] == null ? null : _decodeSort(map['sort']),
      continuation: map['continuation'],
    );
  }

  /// Encodes one search page.
  static Map<String, Object?> encodeSearchResult(SourceSearchResult value) {
    final output = _ApiV1JsonOutput(maxResultBytes);
    final result = output.object();
    final items = result.addList('items');
    for (final item in value.items) {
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
    final map =
        _SourceValueReader(maxResultBytes).read(
              SourceProviderValueKind.searchResult,
              value,
            )!
            as Map<String, Object?>;
    final items = map['items']! as List<Object?>;
    final decodedItems = <SourceTitlePreview>[];
    for (final item in items) {
      final preview = _decodePreview(item);
      decodedItems.add(preview);
    }
    return SourceSearchResult(
      items: decodedItems,
      nextContinuation: map['nextContinuation'],
    );
  }

  /// Encodes complete source title details.
  static Map<String, Object?> encodeTitleDetails(SourceTitleDetails value) {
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
    for (final entry in value.altNames.entries) {
      final names = altNames.addList(entry.key.value);
      _writeStrings(
        names,
        entry.value,
        code: 'alt_names',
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
      code: 'genres',
    );
    _writeStrings(
      result.addList('categories'),
      value.categories.map((item) => item.id),
      code: 'categories',
    );
    _writeStrings(
      result.addList('authors'),
      value.authors,
      code: 'authors',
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
    final map =
        _SourceValueReader(maxResultBytes).read(
              SourceProviderValueKind.titleDetails,
              value,
            )!
            as Map<String, Object?>;
    final altSource = map['altNames']! as Map<String, Object?>;
    final altNames = <LocaleTag, List<String>>{};
    for (final entry in altSource.entries) {
      final locale = LocaleTag.tryParse(entry.key)!;
      altNames[locale] = _decodeStrings(entry.value);
    }
    return SourceTitleDetails(
      id: SourceTitleId(map['id']! as String),
      title: _decodeLocalizedText(map['title']),
      cover: _decodeCover(map['cover']),
      status: _decodeStatus(map['status']),
      type: _decodeType(map['type']),
      altNames: altNames,
      chapters: map['chapters'] as int?,
      views: map['views'] as int?,
      volumes: map['volumes'] as int?,
      favorites: map['favorites'] as int?,
      rating: (map['rating'] as num?)?.toDouble(),
      scoredBy: map['scoredBy'] as int?,
      releasedAt: map['releasedAt'] == null ? null : DateTime.parse(map['releasedAt']! as String),
      endedAt: map['endedAt'] == null ? null : DateTime.parse(map['endedAt']! as String),
      genres: _decodeTaxonomyList(map['genres'], TitleGenre.fromId),
      categories: _decodeTaxonomyList(map['categories'], TitleCategory.fromId),
      authors: _decodeStrings(map['authors']),
      description: map['description'] == null ? null : _decodeLocalizedText(map['description']),
    );
  }

  /// Encodes provider home content.
  static Map<String, Object?> encodeHome(SourceHome value) {
    final output = _ApiV1JsonOutput(maxResultBytes);
    final result = output.object();
    final sections = result.addList('sections');
    for (final section in value.sections) {
      _writeHomeSection(sections.addObject(), section);
    }
    return result.value;
  }

  /// Decodes provider home content.
  static SourceHome decodeHome(Object? value) {
    final map =
        _SourceValueReader(maxResultBytes).read(
              SourceProviderValueKind.home,
              value,
            )!
            as Map<String, Object?>;
    final sections = map['sections']! as List<Object?>;
    final decodedSections = <SourceHomeSection>[];
    for (final section in sections) {
      final decoded = _decodeHomeSection(section);
      decodedSections.add(decoded);
    }
    return SourceHome(decodedSections);
  }

  /// Encodes ordered local search declarations under aggregate semantic limits.
  static Map<String, Object?> encodeSearchSchema(SourceSearchSchema value) {
    final result = _ApiV1JsonOutput(maxResultBytes).object();
    final sections = result.addList('sections');
    for (final section in value.sections) {
      final encoded = sections.addObject()..addScalar('id', section.id);
      _writeLocalizedText(encoded, 'label', section.label);
      encoded.addScalar('kind', section.kind.id);
      final fields = encoded.addList('fields');
      for (final field in section.fields) {
        _writeSearchField(fields.addObject(), field);
      }
    }
    final sorts = result.addList('sorts');
    for (final sort in value.sorts) {
      final encoded = sorts.addObject()..addScalar('id', sort.id);
      _writeLocalizedText(encoded, 'label', sort.label);
      final directions = encoded.addList('directions');
      _writeStrings(
        directions,
        sort.directions.map(_encodeSortDirection),
        code: 'sort.directions',
      );
    }
    return result.value;
  }

  /// Decodes exact ordered declarations and validates all typed defaults.
  static SourceSearchSchema decodeSearchSchema(Object? value) {
    final map =
        _SourceValueReader(maxResultBytes).read(
              SourceProviderValueKind.searchSchema,
              value,
            )!
            as Map<String, Object?>;
    return SourceSearchSchema(
      sections: [
        for (final item in map['sections']! as List<Object?>) _decodeSearchSection(item),
      ],
      sorts: [
        for (final item in map['sorts']! as List<Object?>) _decodeSortDefinition(item),
      ],
    );
  }
}

SourceProviderMethod _method(String method) =>
    SourceProviderMethod.fromId(method) ??
    (throw const SourceApiV1CodecException('method.unknown'));

Object? _decodeContractValue(SourceProviderValueKind kind, Object? value) => switch (kind) {
  SourceProviderValueKind.none => _expectNull(value),
  SourceProviderValueKind.titleId => SourceApiV1Codec.decodeTitleId(value),
  SourceProviderValueKind.searchRequest => SourceApiV1Codec.decodeSearchRequest(value),
  SourceProviderValueKind.searchSchema => SourceApiV1Codec.decodeSearchSchema(value),
  SourceProviderValueKind.searchResult => SourceApiV1Codec.decodeSearchResult(value),
  SourceProviderValueKind.titleDetails => SourceApiV1Codec.decodeTitleDetails(value),
  SourceProviderValueKind.home => SourceApiV1Codec.decodeHome(value),
  SourceProviderValueKind.uri => _decodeUri(value, 'result'),
};

Object? _encodeContractValue(SourceProviderValueKind kind, Object? value, String code) =>
    switch ((kind, value)) {
      (SourceProviderValueKind.none, _) => _expectNull(value),
      (SourceProviderValueKind.titleId, final SourceTitleId value) =>
        SourceApiV1Codec.encodeTitleId(value),
      (SourceProviderValueKind.searchRequest, final SourceSearchRequest value) =>
        SourceApiV1Codec.encodeSearchRequest(value),
      (SourceProviderValueKind.searchSchema, final SourceSearchSchema value) =>
        SourceApiV1Codec.encodeSearchSchema(value),
      (SourceProviderValueKind.searchResult, final SourceSearchResult value) =>
        SourceApiV1Codec.encodeSearchResult(value),
      (SourceProviderValueKind.titleDetails, final SourceTitleDetails value) =>
        SourceApiV1Codec.encodeTitleDetails(value),
      (SourceProviderValueKind.home, final SourceHome value) => SourceApiV1Codec.encodeHome(value),
      (SourceProviderValueKind.uri, final Uri value) => _encodeUri(value, 'result'),
      _ => throw SourceApiV1CodecException(code),
    };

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

const _selectionShapes = <String, Set<String>>{
  'text': {'kind', 'value'},
  'number': {'kind', 'value'},
  'boolean': {'kind', 'value'},
  'singleChoice': {'kind', 'optionId'},
  'multiChoice': {'kind', 'positiveMode', 'included', 'excluded'},
  'range': {'kind', 'min', 'max'},
};
const _fieldShapes = <String, Set<String>>{
  'text': {'id', 'label', 'kind', 'defaultValue'},
  'boolean': {'id', 'label', 'kind', 'defaultValue'},
  'number': {'id', 'label', 'kind', 'min', 'max', 'integerOnly', 'defaultValue'},
  'range': {'id', 'label', 'kind', 'min', 'max', 'integerOnly', 'defaultValue'},
  'singleChoice': {'id', 'label', 'kind', 'options', 'defaultValue'},
  'multiChoice': {
    'id',
    'label',
    'kind',
    'options',
    'defaultPositiveMode',
    'positiveModes',
    'allowExclusion',
    'defaultValue',
  },
};
final Set<String> _selectionIngressKeys = _selectionShapes.values.expand((keys) => keys).toSet();
final Set<String> _fieldIngressKeys = _fieldShapes.values.expand((keys) => keys).toSet();

Object? _expectNull(Object? value) {
  if (value != null) throw const SourceApiV1CodecException('params.must_be_null');
  return null;
}

num _searchNumericJson(Object? value, String code) {
  if (value is! num || !SourceApiV1Validation.isSearchNumber(value)) {
    throw SourceApiV1CodecException(value is int ? '$code.invalid' : code);
  }
  return value;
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

void _checkJsonBounds(Object? value, num? min, num? max, bool integerOnly) {
  final number = _searchNumericJson(value, 'number.invalid');
  if (!SourceApiV1Validation.isWithinBounds(number, min, max, integerOnly: integerOnly)) {
    throw const SourceApiV1CodecException('default.bounds.invalid');
  }
}

SearchSectionKind _decodeSectionKind(Object? value) =>
    SearchSectionKind.fromId(_string(value, 'section.kind')) ??
    (throw const SourceApiV1CodecException('section.kind.unknown'));

PositiveMatchMode _decodePositiveMode(Object? value) =>
    PositiveMatchMode.fromId(_string(value, 'positiveMode')) ??
    (throw const SourceApiV1CodecException('positiveMode.unknown'));

SearchValue _decodeSearchValue(Object? value) {
  final map = value! as Map<String, Object?>;
  final kind = map['kind']! as String;
  return switch (kind) {
    'text' => TextValue(map['value']! as String),
    'number' => NumberValue(map['value']! as num),
    'boolean' => BooleanValue(map['value']! as bool),
    'singleChoice' => SingleChoiceValue(map['optionId']! as String),
    'multiChoice' => MultiChoiceValue(
      positiveMode: _decodePositiveMode(map['positiveMode']),
      included: [for (final id in map['included']! as List<Object?>) id! as String],
      excluded: [for (final id in map['excluded']! as List<Object?>) id! as String],
    ),
    'range' => RangeValue(min: map['min'] as num?, max: map['max'] as num?),
    _ => throw const SourceApiV1CodecException('value.kind.unknown'),
  };
}

// Only completed request selections and declaration defaults enter this writer.
// Their owners enforce local semantics; the output still accounts the whole tree.
void _writeSearchValue(_JsonObjectOutput result, SearchValue value) {
  switch (value) {
    case TextValue():
      result
        ..addScalar('kind', 'text')
        ..addScalar('value', value.value);
    case NumberValue():
      result
        ..addScalar('kind', 'number')
        ..addScalar('value', value.value);
    case BooleanValue():
      result
        ..addScalar('kind', 'boolean')
        ..addScalar('value', value.value);
    case SingleChoiceValue():
      result
        ..addScalar('kind', 'singleChoice')
        ..addScalar('optionId', value.optionId);
    case MultiChoiceValue():
      result
        ..addScalar('kind', 'multiChoice')
        ..addScalar('positiveMode', value.positiveMode.id);
      final included = result.addList('included');
      final excluded = result.addList('excluded');
      for (final pair in [(value.included, included), (value.excluded, excluded)]) {
        pair.$1.forEach(pair.$2.addScalar);
      }
    case RangeValue():
      result.addScalar('kind', 'range');
      if (value.min != null) result.addScalar('min', value.min);
      if (value.max != null) result.addScalar('max', value.max);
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
  result.addScalar('id', field.id);
  _writeLocalizedText(result, 'label', field.label);
  result.addScalar('kind', _fieldKind(field));
  num? min;
  num? max;
  List<ChoiceOption>? options;
  switch (field) {
    case NumberField():
      min = field.min;
      max = field.max;
      if (field.integerOnly) result.addScalar('integerOnly', true);
    case RangeField():
      min = field.min;
      max = field.max;
      if (field.integerOnly) result.addScalar('integerOnly', true);
    case SingleChoiceField():
      options = field.options;
    case MultiChoiceField():
      options = field.options;
      result
        ..addScalar('defaultPositiveMode', field.defaultPositiveMode.id)
        ..addScalar('allowExclusion', field.allowExclusion);
      final modes = result.addList('positiveModes');
      for (final mode in field.positiveModes) {
        modes.addScalar(mode.id);
      }
    case TextField() || BooleanField():
      break;
  }
  if (min != null) result.addScalar('min', min);
  if (max != null) result.addScalar('max', max);
  if (options != null) {
    final encoded = result.addList('options');
    for (final option in options) {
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
  }
  if (field.defaultValue != null) {
    _writeSearchValue(result.addObject('defaultValue'), field.defaultValue!);
  }
}

ChoiceOption _decodeChoiceOption(Object? value) {
  final map = value! as Map<String, Object?>;
  final id = map['id']! as String;
  if (map.containsKey('label')) {
    return ChoiceOption.local(id: id, label: _decodeLocalizedText(map['label']));
  }
  final reference = map['canonical']! as Map<String, Object?>;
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
  final map = value! as Map<String, Object?>;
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
      integerOnly: map['integerOnly'] == true,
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
      defaultPositiveMode: _decodePositiveMode(map['defaultPositiveMode']),
      positiveModes: [
        for (final mode in map['positiveModes']! as List<Object?>) _decodePositiveMode(mode),
      ],
      allowExclusion: map['allowExclusion'] == true,
      defaultValue: defaultValue as MultiChoiceValue?,
    ),
    'range' => RangeField(
      id: id,
      label: label,
      min: map['min'] as num?,
      max: map['max'] as num?,
      integerOnly: map['integerOnly'] == true,
      defaultValue: defaultValue as RangeValue?,
    ),
    _ => throw const SourceApiV1CodecException('field.kind.unknown'),
  };
}

SearchSection _decodeSearchSection(Object? value) {
  final map = value! as Map<String, Object?>;
  return SearchSection(
    id: map['id']! as String,
    label: _decodeLocalizedText(map['label']),
    kind: _decodeSectionKind(map['kind']),
    fields: [for (final field in map['fields']! as List<Object?>) _decodeSearchField(field)],
  );
}

SortDefinition _decodeSortDefinition(Object? value) {
  final map = value! as Map<String, Object?>;
  return SortDefinition(
    id: map['id']! as String,
    label: _decodeLocalizedText(map['label']),
    directions: [
      for (final direction in map['directions']! as List<Object?>) _decodeSortDirection(direction),
    ],
  );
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

String _titleId(String value) {
  if (!SourceApiV1Validation.isTitleId(value)) {
    throw const SourceApiV1CodecException('title.id.invalid');
  }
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
  var count = 0;
  for (final entry in value.values.entries) {
    if (count >= _maxLocales) {
      throw const SourceApiV1CodecException('localized_text.too_many_locales');
    }
    count += 1;
    result.addScalar(
      entry.key.value,
      _boundedString(entry.value, valueBytes, 'localized_text.value'),
    );
  }
}

LocalizedText _decodeLocalizedText(Object? value) => LocalizedText({
  for (final entry in (value! as Map<String, Object?>).entries)
    LocaleTag.tryParse(entry.key)!: entry.value! as String,
});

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
  final map = value as Map<String, Object?>;
  return SourceCover(
    originalUrl: map['originalUrl'] == null ? null : Uri.parse(map['originalUrl']! as String),
    thumbnailUrl: map['thumbnailUrl'] == null ? null : Uri.parse(map['thumbnailUrl']! as String),
  );
}

void _writePreview(_JsonObjectOutput result, SourceTitlePreview value) {
  result.addScalar('id', SourceApiV1Codec.encodeTitleId(value.id));
  _writeLocalizedText(result, 'title', value.title);
  _writeCover(result, 'cover', value.cover);
  result.addScalar('status', _encodeStatus(value.status));
}

SourceTitlePreview _decodePreview(Object? value) {
  final map = value! as Map<String, Object?>;
  return SourceTitlePreview(
    id: SourceTitleId(map['id']! as String),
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
  for (final item in value.items) {
    _writePreview(items.addObject(), item);
  }
}

SourceHomeSection _decodeHomeSection(Object? value) {
  final map = value! as Map<String, Object?>;
  final items = <SourceTitlePreview>[];
  for (final item in map['items']! as List<Object?>) {
    final preview = _decodePreview(item);
    items.add(preview);
  }
  return SourceHomeSection(
    id: map['id']! as String,
    title: _decodeLocalizedText(map['title']),
    kind: _decodeHomeKind(map['kind']),
    layout: _decodeHomeLayout(map['layout']),
    items: items,
  );
}

void _writeSort(_JsonObjectOutput parent, String key, SourceSortSelection value) {
  parent.addObject(key)
    ..addScalar('id', value.id)
    ..addScalar('direction', _encodeSortDirection(value.direction));
}

SourceSortSelection _decodeSort(Object? value) {
  final map = value! as Map<String, Object?>;
  return SourceSortSelection(
    id: map['id']! as String,
    direction: _decodeSortDirection(map['direction']),
  );
}

void _writeStrings(
  _JsonListOutput output,
  Iterable<String> values, {
  required String code,
  int? maxBytes,
}) {
  // Explicit iteration is supported by the embedded interpreter profile.
  for (final value in values) {
    output.addScalar(
      maxBytes == null ? value : _boundedString(value, maxBytes, code),
    );
  }
}

List<String> _decodeStrings(Object? value) => (value! as List<Object?>).cast<String>();

List<T> _decodeTaxonomyList<T>(Object? value, T? Function(String) resolve) => [
  for (final item in value! as List<Object?>) resolve(item! as String)!,
];

String _encodeStatus(TitleStatus value) => value.id;

TitleStatus _decodeStatus(Object? value) => _resolveStatus(_string(value, 'status'));

TitleStatus _resolveStatus(String value) => TitleStatus.fromId(value) ?? TitleStatus.unknown;

String _encodeType(TitleType value) => value.id;

TitleType _decodeType(Object? value) => _resolveType(_string(value, 'type'));

TitleType _resolveType(String value) => TitleType.fromId(value) ?? TitleType.other;

String _encodeHomeKind(SourceHomeSectionKind value) => value.id;

SourceHomeSectionKind _decodeHomeKind(Object? value) =>
    SourceHomeSectionKind.fromId(_string(value, 'home.kind')) ??
    (throw const SourceApiV1CodecException('home.kind.unknown'));

String _encodeHomeLayout(SourceHomeSectionLayout value) => value.id;

SourceHomeSectionLayout _decodeHomeLayout(Object? value) =>
    SourceHomeSectionLayout.fromId(_string(value, 'home.layout')) ??
    (throw const SourceApiV1CodecException('home.layout.unknown'));

String _encodeSortDirection(SourceSortDirection value) => value.id;

SourceSortDirection _decodeSortDirection(Object? value) =>
    SourceSortDirection.fromId(_string(value, 'sort.direction')) ??
    (throw const SourceApiV1CodecException('sort.direction.unknown'));

final class _ApiV1JsonOutput {
  _ApiV1JsonOutput(this.maxBytes);
  final int maxBytes;
  _JsonObjectOutput object() {
    try {
      return _JsonObjectOutput._(
        BoundedJsonCodec(
          maxBytes: maxBytes,
          hardMaxBytes: maxBytes,
          maxContainerDepth: PluginProtocolLimits.maxInvocationPayloadDepth,
        ).objectBuilder(),
        0,
      );
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException(error.code);
    }
  }

  int _serializedBytes(Object? value, int limit) {
    try {
      return BoundedJsonCodec(maxBytes: limit, hardMaxBytes: limit).serializedBytes(value);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException('json.${error.code}');
    }
  }
}

final class _JsonObjectOutput {
  _JsonObjectOutput._(this._builder, this._depth);
  final BoundedJsonObjectBuilder _builder;
  final int _depth;
  Map<String, Object?> get value => _builder.finish();

  int addScalar(String key, Object? value) {
    try {
      return _builder.addScalar(key, value);
    } on PluginProtocolException catch (error) {
      throw _outputFailure(error);
    }
  }

  void addExistingJson(String key, Object? child, {int? maxChildBytes}) {
    try {
      _builder.addJson(key, child, maxChildBytes: maxChildBytes);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException(
        error.code == 'json.too_deep' ? error.code : 'json.${error.code}',
      );
    }
  }

  _JsonObjectOutput addObject(String key) {
    try {
      return _JsonObjectOutput._(_builder.addObject(key), _depth + 1);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException(error.code);
    }
  }

  _JsonListOutput addList(String key) {
    try {
      return _JsonListOutput._(_builder.addList(key), _depth + 1);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException(error.code);
    }
  }
}

final class _JsonListOutput {
  _JsonListOutput._(this._builder, this._depth);
  final BoundedJsonListBuilder _builder;
  final int _depth;
  List<Object?> get value => _builder.finish();
  int addScalar(Object? value) {
    try {
      return _builder.addScalar(value);
    } on PluginProtocolException catch (error) {
      throw _outputFailure(error);
    }
  }

  _JsonObjectOutput addObject() {
    try {
      return _JsonObjectOutput._(_builder.addObject(), _depth + 1);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException(error.code);
    }
  }
}

SourceApiV1CodecException _outputFailure(PluginProtocolException error) =>
    SourceApiV1CodecException(switch (error.code) {
      'json.serialized_too_large' ||
      'json.too_many_nodes' ||
      'json.too_deep' ||
      'json.collection_too_large' => error.code,
      _ => 'json.${error.code}',
    });

// Structural reception owns normalization and capture. Typed materialization
// consumes its completed graph; it never reparses the caller's containers.
final class _SourceValueReader {
  _SourceValueReader(this.maxBytes) : _output = _ApiV1JsonOutput(maxBytes);

  final int maxBytes;
  final _ApiV1JsonOutput _output;
  var _rawBytes = 0;
  var _rawNodes = 0;

  Object? read(SourceProviderValueKind kind, Object? value) {
    try {
      switch (kind) {
        case SourceProviderValueKind.none:
          _expectNull(value);
          _rawScalar(value);
          return null;
        case SourceProviderValueKind.titleId:
          final id = _titleId(_string(value, 'title.id'));
          _rawScalar(value);
          return id;
        case SourceProviderValueKind.uri:
          _decodeUri(value, 'result');
          _rawScalar(value);
          return value;
        case SourceProviderValueKind.searchRequest:
          final out = _output.object();
          _request(out, value);
          return out.value;
        case SourceProviderValueKind.searchResult:
          final out = _output.object();
          _page(out, value);
          return out.value;
        case SourceProviderValueKind.searchSchema:
          final out = _output.object();
          _schema(out, value);
          return out.value;
        case SourceProviderValueKind.titleDetails:
          final out = _output.object();
          _title(out, value);
          return out.value;
        case SourceProviderValueKind.home:
          final out = _output.object();
          _home(out, value);
          return out.value;
      }
    } on SourceApiV1CodecException catch (error) {
      if (error.code.startsWith('json.') && !error.code.startsWith('json.json.')) {
        throw SourceApiV1CodecException('json.${error.code}');
      }
      rethrow;
    }
  }

  void _rawReserve(int bytes, int nodes) {
    _rawBytes += bytes;
    _rawNodes += nodes;
    if (_rawBytes > maxBytes) throw const SourceApiV1CodecException('json.serialized_too_large');
    if (_rawNodes > PluginProtocolLimits.maxJsonNodes) {
      throw const SourceApiV1CodecException('json.too_many_nodes');
    }
  }

  int _rawScalar(Object? value) {
    final bytes = _output._serializedBytes(value, maxBytes);
    _rawReserve(bytes, 1);
    return bytes;
  }

  void _scalar(_JsonObjectOutput out, String key, Object? raw, Object? canonical) {
    if (identical(raw, canonical)) {
      _rawReserve(out.addScalar(key, canonical), 1);
    } else {
      _rawScalar(raw);
      out.addScalar(key, canonical);
    }
  }

  void _item(_JsonListOutput out, Object? raw, Object? canonical) {
    if (identical(raw, canonical)) {
      _rawReserve(out.addScalar(canonical), 1);
    } else {
      _rawScalar(raw);
      out.addScalar(canonical);
    }
  }

  Map<String, Object?> _map(
    Object? value,
    Set<String> allowed,
    Set<String> required,
    String code,
    int depth,
  ) {
    final map = _dynamicMap(value, allowed.length, code, '$code.fields.invalid');
    for (final key in map.keys) {
      if (!allowed.contains(key)) throw SourceApiV1CodecException('$code.fields.invalid');
    }
    for (final key in required) {
      if (!map.containsKey(key)) throw SourceApiV1CodecException('$code.fields.invalid');
    }
    _countMap(map, depth);
    return map;
  }

  Map<String, Object?> _dynamicMap(Object? value, int max, String code, [String? sizeCode]) {
    if (value is! Map<Object?, Object?>) throw SourceApiV1CodecException('$code.not_object');
    final length = value.length;
    if (length < 0 || length > max) throw SourceApiV1CodecException(sizeCode ?? '$code.too_many');
    // A bounded shallow snapshot pins field references before any descendant
    // can invoke a custom container. Only the completed output is retained.
    final fields = <String, Object?>{};
    var count = 0;
    for (final entry in value.entries) {
      _length(value.length, length);
      if (count++ >= length) throw const SourceApiV1CodecException('json.collection_mutated');
      final key = entry.key;
      if (key is! String) throw SourceApiV1CodecException('$code.key.invalid');
      if (fields.containsKey(key)) throw const SourceApiV1CodecException('json.collection_mutated');
      fields[key] = entry.value;
    }
    _length(value.length, length);
    if (count != length) throw const SourceApiV1CodecException('json.collection_mutated');
    return fields;
  }

  void _rawKey(String key) => _rawReserve(_output._serializedBytes(key, maxBytes) + 1, 0);

  void _countMap(Map<String, Object?> fields, int depth) {
    _container(depth, fields.length);
    fields.keys.forEach(_rawKey);
  }

  (List<Object?>, int) _array(Object? value, int max, String code, int depth) {
    if (value is! List<Object?>) throw SourceApiV1CodecException('$code.not_list');
    final length = value.length;
    if (length < 0 || length > max) throw SourceApiV1CodecException('$code.too_many');
    _container(depth, length);
    return (value, length);
  }

  void _container(int depth, int length) {
    if (depth > PluginProtocolLimits.maxInvocationPayloadDepth) {
      throw const SourceApiV1CodecException('json.too_deep');
    }
    _rawReserve(2 + (length == 0 ? 0 : length - 1), 1);
  }

  void _length(int current, int expected) {
    if (current != expected) throw const SourceApiV1CodecException('json.collection_mutated');
  }

  void _finishMap(Object? raw, Map<String, Object?> fields) =>
      _length((raw! as Map<Object?, Object?>).length, fields.length);

  void _localized(
    _JsonObjectOutput parent,
    String key,
    Object? raw, [
    int valueBytes = _maxLocalizedValueBytes,
  ]) {
    final values = _dynamicMap(raw, _maxLocales, 'localized_text', 'localized_text.size.invalid');
    if (values.isEmpty) throw const SourceApiV1CodecException('localized_text.size.invalid');
    _container(parent._depth + 1, values.length);
    final locales = <LocaleTag>{};
    final out = parent.addObject(key);
    for (final entry in values.entries) {
      final locale = LocaleTag.tryParse(entry.key);
      if (locale == null) throw const SourceApiV1CodecException('locale.invalid');
      if (!locales.add(locale)) throw const SourceApiV1CodecException('locale.duplicate');
      final text = _boundedString(
        _string(entry.value, 'localized_text.value'),
        valueBytes,
        'localized_text.value',
      );
      _rawKey(entry.key);
      _scalar(out, entry.key, entry.value, text);
    }
    _finishMap(raw, values);
  }

  void _cover(_JsonObjectOutput parent, Object? raw) {
    if (raw == null) {
      _scalar(parent, 'cover', null, null);
      return;
    }
    final map = _map(
      raw,
      const {'originalUrl', 'thumbnailUrl'},
      const {},
      'cover',
      parent._depth + 1,
    );
    final out = parent.addObject('cover');
    for (final key in const ['originalUrl', 'thumbnailUrl']) {
      if (map.containsKey(key)) {
        final value = map[key];
        if (value != null) {
          _decodeUri(value, key == 'originalUrl' ? 'cover.original' : 'cover.thumbnail');
        }
        _scalar(out, key, value, value);
      }
    }
    _finishMap(raw, map);
  }

  String _preview(_JsonObjectOutput out, Object? raw) {
    final map = _map(
      raw,
      const {'id', 'title', 'cover', 'status'},
      const {'id', 'title', 'cover', 'status'},
      'preview',
      out._depth,
    );
    final id = _titleId(_string(map['id'], 'title.id'));
    _scalar(out, 'id', map['id'], id);
    _localized(out, 'title', map['title']);
    _cover(out, map['cover']);
    _scalar(out, 'status', map['status'], _decodeStatus(map['status']).id);
    _finishMap(raw, map);
    return id;
  }

  void _previews(
    _JsonListOutput out,
    Object? raw,
    int max,
    String code, {
    required String duplicateCode,
  }) {
    final (values, length) = _array(raw, max, code, out._depth);
    final ids = <String>{};
    for (var index = 0; index < length; index++) {
      _length(values.length, length);
      final id = _preview(out.addObject(), values[index]);
      if (!ids.add(id)) throw SourceApiV1CodecException(duplicateCode);
    }
    _length(values.length, length);
  }

  void _opaque(_JsonObjectOutput out, String key, Object? raw) {
    final remaining = maxBytes - _rawBytes;
    if (remaining <= 0) throw const SourceApiV1CodecException('json.serialized_too_large');
    try {
      final capture = BoundedJsonCodec(
        maxBytes: remaining < _maxContinuationBytes ? remaining : _maxContinuationBytes,
        hardMaxBytes: maxBytes,
      ).capture(raw);
      if (capture.maxContainerDepth >= 0 &&
          out._depth + 1 + capture.maxContainerDepth >
              PluginProtocolLimits.maxInvocationPayloadDepth) {
        throw const SourceApiV1CodecException('json.too_deep');
      }
      _rawReserve(capture.serializedBytes, capture.nodes);
      out.addExistingJson(key, capture.value, maxChildBytes: _maxContinuationBytes);
    } on PluginProtocolException catch (error) {
      throw SourceApiV1CodecException('json.${error.code}');
    }
  }

  void _request(_JsonObjectOutput out, Object? raw) {
    final map = _map(
      raw,
      const {'query', 'values', 'sort', 'continuation'},
      const {'values'},
      'search_request',
      out._depth,
    );
    if (map.containsKey('query')) {
      final value = _optionalString(map['query'], SourceApiV1Limits.maxSearchTextBytes, 'query');
      _scalar(out, 'query', map['query'], value);
    }
    final values = _dynamicMap(map['values'], SourceApiV1Limits.maxSelectedValues, 'values');
    _container(out._depth + 1, values.length);
    final selected = out.addObject('values');
    for (final entry in values.entries) {
      _id(entry.key, 'field.id');
      _rawKey(entry.key);
      _selection(selected.addObject(entry.key), entry.value);
    }
    _finishMap(map['values'], values);
    if (map.containsKey('sort')) {
      if (map['sort'] == null) {
        _scalar(out, 'sort', null, null);
      } else {
        _sort(out.addObject('sort'), map['sort']);
      }
    }
    if (map.containsKey('continuation')) _opaque(out, 'continuation', map['continuation']);
    _finishMap(raw, map);
  }

  void _page(_JsonObjectOutput out, Object? raw) {
    final map = _map(
      raw,
      const {'items', 'nextContinuation'},
      const {'items'},
      'search_result',
      out._depth,
    );
    _previews(
      out.addList('items'),
      map['items'],
      _maxSearchItems,
      'search.items',
      duplicateCode: 'search.item.duplicate',
    );
    if (map.containsKey('nextContinuation')) {
      _opaque(out, 'nextContinuation', map['nextContinuation']);
    }
    _finishMap(raw, map);
  }

  void _strings(_JsonListOutput out, Object? raw, int max, int bytes, String code) {
    final (values, length) = _array(raw, max, code, out._depth);
    final seen = <String>{};
    for (var index = 0; index < length; index++) {
      _length(values.length, length);
      final value = values[index];
      final text = _boundedString(_string(value, code), bytes, code);
      if (!seen.add(text)) throw SourceApiV1CodecException('$code.duplicate');
      _item(out, value, text);
    }
    _length(values.length, length);
  }

  void _taxonomy(_JsonListOutput out, Object? raw, String? Function(String) resolve, String code) {
    final (values, length) = _array(
      raw,
      PluginProtocolLimits.maxCollectionLength,
      code,
      out._depth,
    );
    final seen = <String>{};
    for (var index = 0; index < length; index++) {
      _length(values.length, length);
      final source = _string(values[index], code);
      final canonical = resolve(source);
      if (canonical == null) {
        _rawScalar(source);
      } else {
        if (!seen.add(canonical)) throw SourceApiV1CodecException('$code.duplicate');
        _item(out, source, canonical);
      }
    }
    _length(values.length, length);
  }

  void _title(_JsonObjectOutput out, Object? raw) {
    final map = _map(
      raw,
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
      out._depth,
    );
    _scalar(out, 'id', map['id'], _titleId(_string(map['id'], 'title.id')));
    _localized(out, 'title', map['title']);
    _cover(out, map['cover']);
    _scalar(out, 'status', map['status'], _decodeStatus(map['status']).id);
    _scalar(out, 'type', map['type'], _decodeType(map['type']).id);
    final names = _dynamicMap(
      map['altNames'],
      _maxLocales,
      'alt_names',
      'alt_names.too_many_locales',
    );
    _container(out._depth + 1, names.length);
    final alt = out.addObject('altNames');
    final locales = <LocaleTag>{};
    for (final entry in names.entries) {
      final locale = LocaleTag.tryParse(entry.key);
      if (locale == null) throw const SourceApiV1CodecException('locale.invalid');
      if (!locales.add(locale)) throw const SourceApiV1CodecException('locale.duplicate');
      _rawKey(entry.key);
      _strings(
        alt.addList(entry.key),
        entry.value,
        _maxAlternativeNames,
        _maxLocalizedValueBytes,
        'alt_names',
      );
    }
    _finishMap(map['altNames'], names);
    for (final key in const ['chapters', 'views', 'volumes', 'favorites', 'scoredBy']) {
      if (map.containsKey(key)) {
        _optionalNonnegativeInt(map[key], key);
        _scalar(out, key, map[key], map[key]);
      }
    }
    if (map.containsKey('rating')) {
      _optionalFiniteDouble(map['rating'], 'rating');
      _scalar(out, 'rating', map['rating'], map['rating']);
    }
    for (final key in const ['releasedAt', 'endedAt']) {
      if (map.containsKey(key)) {
        _optionalDateTime(map[key], key);
        _scalar(out, key, map[key], map[key]);
      }
    }
    _taxonomy(out.addList('genres'), map['genres'], (id) => TitleGenre.fromId(id)?.id, 'genres');
    _taxonomy(
      out.addList('categories'),
      map['categories'],
      (id) => TitleCategory.fromId(id)?.id,
      'categories',
    );
    _strings(out.addList('authors'), map['authors'], _maxAuthors, 4096, 'authors');
    if (map.containsKey('description')) {
      if (map['description'] == null) {
        _scalar(out, 'description', null, null);
      } else {
        _localized(out, 'description', map['description'], _maxDescriptionBytes);
      }
    }
    _finishMap(raw, map);
  }

  void _home(_JsonObjectOutput out, Object? raw) {
    final map = _map(raw, const {'sections'}, const {'sections'}, 'home', out._depth);
    final sections = out.addList('sections');
    final (values, length) = _array(
      map['sections'],
      _maxHomeSections,
      'home.sections',
      sections._depth,
    );
    final ids = <String>{};
    for (var index = 0; index < length; index++) {
      _length(values.length, length);
      final sectionSource = values[index];
      final section = _map(
        sectionSource,
        const {'id', 'title', 'kind', 'layout', 'items'},
        const {'id', 'title', 'kind', 'layout', 'items'},
        'home.section',
        sections._depth + 1,
      );
      final id = _id(_string(section['id'], 'home.section.id'), 'home.section.id');
      if (!ids.add(id)) throw const SourceApiV1CodecException('home.section.duplicate');
      final target = sections.addObject();
      _scalar(target, 'id', section['id'], id);
      _localized(target, 'title', section['title']);
      _scalar(target, 'kind', section['kind'], _decodeHomeKind(section['kind']).id);
      _scalar(target, 'layout', section['layout'], _decodeHomeLayout(section['layout']).id);
      _previews(
        target.addList('items'),
        section['items'],
        _maxHomeSectionItems,
        'home.items',
        duplicateCode: 'home.item.duplicate',
      );
      _finishMap(sectionSource, section);
    }
    _length(values.length, length);
    _finishMap(raw, map);
  }

  void _sort(_JsonObjectOutput out, Object? raw) {
    final map = _map(raw, const {'id', 'direction'}, const {'id', 'direction'}, 'sort', out._depth);
    _scalar(out, 'id', map['id'], _id(_string(map['id'], 'sort.id'), 'sort.id'));
    _scalar(out, 'direction', map['direction'], _decodeSortDirection(map['direction']).id);
    _finishMap(raw, map);
  }

  void _selection(_JsonObjectOutput out, Object? raw) {
    final map = _dynamicMap(raw, _selectionIngressKeys.length, 'value');
    final kind = _string(map['kind'], 'value.kind');
    final keys = _selectionShapes[kind];
    if (keys == null) throw const SourceApiV1CodecException('value.kind.unknown');
    _keys(map, keys, kind == 'range' ? const {'kind'} : keys, 'value');
    _countMap(map, out._depth);
    _scalar(out, 'kind', map['kind'], kind);
    switch (kind) {
      case 'text':
        final text = _string(map['value'], 'value.text');
        if (!SourceApiV1Validation.isBoundedText(text, SourceApiV1Limits.maxSearchTextBytes)) {
          throw const SourceApiV1CodecException('value.text.too_large');
        }
        _scalar(out, 'value', text, text);
      case 'number':
        _scalar(out, 'value', map['value'], _searchNumericJson(map['value'], 'value.number'));
      case 'boolean':
        if (map['value'] is! bool) throw const SourceApiV1CodecException('value.boolean');
        _scalar(out, 'value', map['value'], map['value']);
      case 'singleChoice':
        _scalar(
          out,
          'optionId',
          map['optionId'],
          _id(_string(map['optionId'], 'option.id'), 'option.id'),
        );
      case 'multiChoice':
        _scalar(
          out,
          'positiveMode',
          map['positiveMode'],
          _decodePositiveMode(map['positiveMode']).id,
        );
        final (included, inLength) = _array(
          map['included'],
          SourceApiV1Limits.maxChoiceSelections,
          'included',
          out._depth + 1,
        );
        final (excluded, exLength) = _array(
          map['excluded'],
          SourceApiV1Limits.maxChoiceSelections,
          'excluded',
          out._depth + 1,
        );
        if (inLength + exLength > SourceApiV1Limits.maxChoiceSelections) {
          throw const SourceApiV1CodecException('choices.too_many');
        }
        final ids = <String>{};
        final inTarget = out.addList('included');
        final exTarget = out.addList('excluded');
        for (final pair in [(included, inTarget, inLength), (excluded, exTarget, exLength)]) {
          for (var index = 0; index < pair.$3; index++) {
            _length(pair.$1.length, pair.$3);
            final source = pair.$1[index];
            final id = _id(_string(source, 'option.id'), 'option.id');
            if (!ids.add(id)) {
              throw const SourceApiV1CodecException('choices.duplicate_or_intersecting');
            }
            _item(pair.$2, source, id);
          }
          _length(pair.$1.length, pair.$3);
        }
      case 'range':
        final min = map['min'] == null ? null : _searchNumericJson(map['min'], 'range.min');
        final max = map['max'] == null ? null : _searchNumericJson(map['max'], 'range.max');
        if (min == null && max == null) {
          throw const SourceApiV1CodecException('range.empty');
        }
        if (!SourceApiV1Validation.areOrderedBounds(min, max)) {
          throw const SourceApiV1CodecException('range.order.invalid');
        }
        for (final key in const ['min', 'max']) {
          if (map.containsKey(key)) {
            if (map[key] == null) {
              _rawScalar(null);
            } else {
              _scalar(out, key, map[key], map[key]);
            }
          }
        }
    }
    _finishMap(raw, map);
  }

  void _keys(Map<String, Object?> map, Set<String> allowed, Set<String> required, String code) {
    if (map.length > allowed.length) throw SourceApiV1CodecException('$code.fields.invalid');
    for (final key in map.keys) {
      if (!allowed.contains(key)) throw SourceApiV1CodecException('$code.fields.invalid');
    }
    for (final key in required) {
      if (!map.containsKey(key)) throw SourceApiV1CodecException('$code.fields.invalid');
    }
  }

  void _schema(_JsonObjectOutput out, Object? raw) {
    final map = _map(
      raw,
      const {'sections', 'sorts'},
      const {'sections', 'sorts'},
      'search_schema',
      out._depth,
    );
    final sections = out.addList('sections');
    final (rawSections, sectionLength) = _array(
      map['sections'],
      SourceApiV1Limits.maxSearchSections,
      'sections',
      sections._depth,
    );
    final sectionIds = <String>{};
    final fieldIds = <String>{};
    for (var index = 0; index < sectionLength; index++) {
      _length(rawSections.length, sectionLength);
      final sectionSource = rawSections[index];
      final section = _map(
        sectionSource,
        const {'id', 'label', 'kind', 'fields'},
        const {'id', 'label', 'kind', 'fields'},
        'section',
        sections._depth + 1,
      );
      final id = _id(_string(section['id'], 'section.id'), 'section.id');
      if (!sectionIds.add(id)) throw const SourceApiV1CodecException('sections.invalid');
      final target = sections.addObject();
      _scalar(target, 'id', section['id'], id);
      _localized(target, 'label', section['label']);
      _scalar(target, 'kind', section['kind'], _decodeSectionKind(section['kind']).id);
      final fields = target.addList('fields');
      final (rawFields, fieldLength) = _array(
        section['fields'],
        SourceApiV1Limits.maxSearchFields,
        'fields',
        fields._depth,
      );
      if (fieldIds.length + fieldLength > SourceApiV1Limits.maxSearchFields) {
        throw const SourceApiV1CodecException('fields.too_many');
      }
      for (var fieldIndex = 0; fieldIndex < fieldLength; fieldIndex++) {
        _length(rawFields.length, fieldLength);
        final fieldId = _field(fields.addObject(), rawFields[fieldIndex]);
        if (!fieldIds.add(fieldId)) throw const SourceApiV1CodecException('fields.duplicate');
      }
      _length(rawFields.length, fieldLength);
      _finishMap(sectionSource, section);
    }
    _length(rawSections.length, sectionLength);
    final sorts = out.addList('sorts');
    final (rawSorts, sortLength) = _array(
      map['sorts'],
      SourceApiV1Limits.maxSearchSorts,
      'sorts',
      sorts._depth,
    );
    final sortIds = <String>{};
    for (var index = 0; index < sortLength; index++) {
      _length(rawSorts.length, sortLength);
      final sortSource = rawSorts[index];
      final sort = _map(
        sortSource,
        const {'id', 'label', 'directions'},
        const {'id', 'label', 'directions'},
        'sort_definition',
        sorts._depth + 1,
      );
      final id = _id(_string(sort['id'], 'sort.id'), 'sort.id');
      if (!sortIds.add(id)) throw const SourceApiV1CodecException('sorts.invalid');
      final target = sorts.addObject();
      _scalar(target, 'id', sort['id'], id);
      _localized(target, 'label', sort['label']);
      final directions = target.addList('directions');
      final (rawDirections, directionLength) = _array(
        sort['directions'],
        2,
        'directions',
        directions._depth,
      );
      if (directionLength == 0) throw const SourceApiV1CodecException('directions.empty');
      final seen = <SourceSortDirection>{};
      for (var directionIndex = 0; directionIndex < directionLength; directionIndex++) {
        _length(rawDirections.length, directionLength);
        final rawDirection = rawDirections[directionIndex];
        final direction = _decodeSortDirection(rawDirection);
        if (!seen.add(direction)) throw const SourceApiV1CodecException('directions.duplicate');
        _item(directions, rawDirection, direction.id);
      }
      _length(rawDirections.length, directionLength);
      _finishMap(sortSource, sort);
    }
    _length(rawSorts.length, sortLength);
    _finishMap(raw, map);
  }

  String _field(_JsonObjectOutput out, Object? raw) {
    final map = _dynamicMap(raw, _fieldIngressKeys.length, 'field');
    final kind = _string(map['kind'], 'field.kind');
    final allowed = _fieldShapes[kind];
    if (allowed == null) throw const SourceApiV1CodecException('field.kind.unknown');
    final required = switch (kind) {
      'singleChoice' => const {'id', 'label', 'kind', 'options'},
      'multiChoice' => const {
        'id',
        'label',
        'kind',
        'options',
        'defaultPositiveMode',
        'positiveModes',
      },
      _ => const {'id', 'label', 'kind'},
    };
    _keys(map, allowed, required, 'field');
    _countMap(map, out._depth);
    final id = _id(_string(map['id'], 'field.id'), 'field.id');
    _scalar(out, 'id', map['id'], id);
    _localized(out, 'label', map['label']);
    _scalar(out, 'kind', map['kind'], kind);
    final integerOnly = map['integerOnly'] == true;
    if (map.containsKey('integerOnly')) {
      if (map['integerOnly'] is! bool) {
        throw const SourceApiV1CodecException('field.integerOnly.invalid');
      }
      _scalar(out, 'integerOnly', map['integerOnly'], integerOnly);
    }
    final min = map['min'] == null ? null : _searchNumericJson(map['min'], 'field.min');
    final max = map['max'] == null ? null : _searchNumericJson(map['max'], 'field.max');
    if (!SourceApiV1Validation.areOrderedBounds(min, max, integerOnly: integerOnly)) {
      throw const SourceApiV1CodecException('field.bounds.invalid');
    }
    for (final key in const ['min', 'max']) {
      if (map.containsKey(key)) _scalar(out, key, map[key], map[key]);
    }
    final optionIds = <String>{};
    final modeIds = kind == 'multiChoice' ? <String>{} : const <String>{};
    if (kind == 'singleChoice' || kind == 'multiChoice') {
      final options = out.addList('options');
      final (values, length) = _array(
        map['options'],
        SourceApiV1Limits.maxChoiceOptions,
        'options',
        options._depth,
      );
      if (length == 0) throw const SourceApiV1CodecException('options.empty');
      for (var index = 0; index < length; index++) {
        _length(values.length, length);
        final optionSource = values[index];
        final option = _map(
          optionSource,
          const {'id', 'label', 'canonical'},
          const {'id'},
          'option',
          options._depth + 1,
        );
        final optionId = _id(_string(option['id'], 'option.id'), 'option.id');
        if (!optionIds.add(optionId)) throw const SourceApiV1CodecException('options.duplicate');
        if (option.containsKey('label') == option.containsKey('canonical')) {
          throw const SourceApiV1CodecException('option.label_owner.invalid');
        }
        final target = options.addObject();
        _scalar(target, 'id', option['id'], optionId);
        if (option.containsKey('label')) {
          _localized(target, 'label', option['label']);
        } else {
          final reference = _map(
            option['canonical'],
            const {'family', 'id'},
            const {'family', 'id'},
            'canonical',
            target._depth + 1,
          );
          final family = _string(reference['family'], 'canonical.family');
          final canonicalId = _id(_string(reference['id'], 'canonical.id'), 'canonical.id');
          final known = switch (family) {
            'genre' => TitleGenre.fromId(canonicalId) != null,
            'category' => TitleCategory.fromId(canonicalId) != null,
            'status' => TitleStatus.fromId(canonicalId) != null,
            'type' => TitleType.fromId(canonicalId) != null,
            _ => false,
          };
          if (!known) throw const SourceApiV1CodecException('canonical.unknown');
          final canonical = target.addObject('canonical');
          _scalar(canonical, 'family', reference['family'], family);
          _scalar(canonical, 'id', reference['id'], canonicalId);
          _finishMap(option['canonical'], reference);
        }
        _finishMap(optionSource, option);
      }
      _length(values.length, length);
    }
    if (kind == 'multiChoice') {
      _scalar(
        out,
        'defaultPositiveMode',
        map['defaultPositiveMode'],
        _decodePositiveMode(map['defaultPositiveMode']).id,
      );
      final modes = out.addList('positiveModes');
      final (rawModes, modeCount) = _array(map['positiveModes'], 2, 'positiveModes', modes._depth);
      for (var index = 0; index < modeCount; index++) {
        final source = rawModes[index];
        final mode = _decodePositiveMode(source).id;
        if (!modeIds.add(mode)) throw const SourceApiV1CodecException('positiveModes.duplicate');
        _item(modes, source, mode);
      }
      _length(rawModes.length, modeCount);
      if (!modeIds.contains(map['defaultPositiveMode'])) {
        throw const SourceApiV1CodecException('positiveModes.default.unsupported');
      }
      if (map.containsKey('allowExclusion')) {
        if (map['allowExclusion'] is! bool) {
          throw const SourceApiV1CodecException('field.exclusion.invalid');
        }
        _scalar(out, 'allowExclusion', map['allowExclusion'], map['allowExclusion']);
      }
    }
    if (map.containsKey('defaultValue')) {
      final target = out.addObject('defaultValue');
      _selection(target, map['defaultValue']);
      final selected = target.value;
      if (selected['kind'] != kind) throw const SourceApiV1CodecException('default.type.invalid');
      if (kind == 'number') _checkJsonBounds(selected['value'], min, max, integerOnly);
      if (kind == 'range') {
        if (selected['min'] != null) _checkJsonBounds(selected['min'], min, max, integerOnly);
        if (selected['max'] != null) _checkJsonBounds(selected['max'], min, max, integerOnly);
      }
      if (kind == 'singleChoice' && !optionIds.contains(selected['optionId'])) {
        throw const SourceApiV1CodecException('default.option.unknown');
      }
      if (kind == 'multiChoice') {
        if (selected['positiveMode'] != map['defaultPositiveMode']) {
          throw const SourceApiV1CodecException('default.positiveMode.inconsistent');
        }
        if (!modeIds.contains(selected['positiveMode'])) {
          throw const SourceApiV1CodecException('default.positiveMode.unsupported');
        }
        final excluded = selected['excluded']! as List<Object?>;
        if (map['allowExclusion'] != true && excluded.isNotEmpty) {
          throw const SourceApiV1CodecException('default.exclusion.disabled');
        }
        for (final values in [selected['included']! as List<Object?>, excluded]) {
          for (final optionId in values) {
            if (!optionIds.contains(optionId)) {
              throw const SourceApiV1CodecException('default.option.unknown');
            }
          }
        }
      }
    }
    _finishMap(raw, map);
    return id;
  }
}
