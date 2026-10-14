import 'dart:collection';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';
import 'package:shinga_plugin_sdk/src/taxonomy.dart';

/// A provider-local stable title identifier.
final class SourceTitleId {
  /// Creates a nonblank title identity within its separate UTF-8 ceiling.
  SourceTitleId(this.value) {
    if (!SourceApiV1Validation.isTitleId(value)) {
      throw ArgumentError.value(value, 'value', 'must be nonblank and bounded');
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
  /// Captures read-only collections, including every alternative-name list.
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
       genres = _validateUnique<TitleGenre>(
         genres,
         'genres',
         PluginProtocolLimits.maxCollectionLength,
       ),
       categories = _validateUnique<TitleCategory>(
         categories,
         'categories',
         PluginProtocolLimits.maxCollectionLength,
       ),
       authors = _validateUnique<String>(authors, 'authors', SourceApiV1Limits.maxAuthors) {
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

  /// Owned read-only alternative names grouped by locale.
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

  /// Owned read-only canonical genres in provider order.
  final List<TitleGenre> genres;

  /// Owned read-only canonical categories in provider order.
  final List<TitleCategory> categories;

  /// Owned read-only author names in provider order.
  final List<String> authors;

  /// Localized description when supplied.
  final LocalizedText? description;
}

/// Semantic meaning of a provider home section.
enum SourceHomeSectionKind {
  /// Personalized or provider-recommended titles.
  recommended('recommended'),

  /// Recently added or updated titles.
  latest('latest'),

  /// Provider popularity ordering.
  popular('popular'),

  /// Provider trending ordering.
  trending('trending'),

  /// A provider-specific section not aggregated globally.
  custom('custom');

  const SourceHomeSectionKind(this.id);

  /// The stable Plugin API identifier.
  final String id;

  /// Resolves an exact Plugin API identifier.
  static SourceHomeSectionKind? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// Provider-screen layout for a home section.
enum SourceHomeSectionLayout {
  /// Horizontal carousel presentation.
  carousel('carousel'),

  /// Grid presentation.
  grid('grid');

  const SourceHomeSectionLayout(this.id);

  /// The stable Plugin API identifier.
  final String id;

  /// Resolves an exact Plugin API identifier.
  static SourceHomeSectionLayout? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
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
    _searchId(id);
  }

  /// The provider-local stable section identifier.
  final String id;

  /// Localized section title.
  final LocalizedText title;

  /// Semantic section meaning.
  final SourceHomeSectionKind kind;

  /// Provider-screen presentation.
  final SourceHomeSectionLayout layout;

  /// Owned read-only title previews in provider order.
  final List<SourceTitlePreview> items;
}

/// Ordered provider home content.
final class SourceHome {
  /// Creates home content with unique section identifiers.
  SourceHome(List<SourceHomeSection> sections) : sections = _validateHomeSections(sections);

  /// Owned read-only sections in provider order.
  final List<SourceHomeSection> sections;
}

/// Direction applied to a provider-local sort.
enum SourceSortDirection {
  /// Lowest or earliest value first.
  ascending('ascending'),

  /// Highest or latest value first.
  descending('descending');

  const SourceSortDirection(this.id);

  /// The stable Plugin API identifier.
  final String id;

  /// Resolves an exact Plugin API identifier.
  static SourceSortDirection? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// A provider-local ordering and its supported directions, without defaults.
final class SortDefinition {
  /// Creates an ordering with at least one unique direction.
  SortDefinition({
    required this.id,
    required this.label,
    required List<SourceSortDirection> directions,
  }) : directions = _captureList<SourceSortDirection>(directions, 2) {
    _searchId(id);
    if (this.directions.isEmpty) throw ArgumentError('Sort directions must not be empty.');
    _requireUnique(this.directions, 'directions');
  }

  /// Stable provider-local sort ID.
  final String id;

  /// Provider-owned localized label.
  final LocalizedText label;

  /// Allowed ordering directions.
  final List<SourceSortDirection> directions;
}

/// One explicit provider-local ordering selection.
final class SourceSortSelection {
  /// Creates an ordering selection without an implicit direction.
  SourceSortSelection({required this.id, required this.direction}) {
    _searchId(id);
  }

  /// Selected provider-local sort ID.
  final String id;

  /// Explicit ordering direction.
  final SourceSortDirection direction;
}

/// A typed selection; absence from the request map means unset.
sealed class SearchValue {
  /// Creates a typed selection base.
  const SearchValue();
}

/// A free-form text selection.
final class TextValue extends SearchValue {
  /// Creates an explicit text value.
  const TextValue(this.value);

  /// Selected text, including an explicitly empty string.
  final String value;
}

/// An explicit finite numeric selection.
final class NumberValue extends SearchValue {
  /// Creates a finite value with JS-safe integer precision.
  NumberValue(this.value) {
    _searchNumber(value);
  }

  /// Selected number; zero is not unset.
  final num value;
}

/// An explicit boolean selection.
final class BooleanValue extends SearchValue {
  /// Creates a boolean selection.
  const BooleanValue(this.value);

  /// Selected boolean; false is not unset.
  final bool value;
}

/// One selected provider-local option ID.
final class SingleChoiceValue extends SearchValue {
  /// Creates a single option selection.
  SingleChoiceValue(this.optionId) {
    _searchId(optionId);
  }

  /// Selected local option ID, not a taxonomy ID or site parameter.
  final String optionId;
}

/// Positive and negative selections in one choice field.
final class MultiChoiceValue extends SearchValue {
  /// Creates duplicate-free disjoint selections within the combined ceiling.
  factory MultiChoiceValue({
    required PositiveMatchMode positiveMode,
    List<String> included = const [],
    List<String> excluded = const [],
  }) {
    final positive = _captureIncluded(included, excluded);
    final negative = _captureList<String>(
      excluded,
      SourceApiV1Limits.maxChoiceSelections - positive.length,
    );
    return MultiChoiceValue._(positiveMode, positive, negative);
  }

  MultiChoiceValue._(this.positiveMode, this.included, this.excluded) {
    _validateChoiceSelections(this);
  }

  /// Explicit ANY/ALL semantics; exclusions apply regardless of this mode.
  final PositiveMatchMode positiveMode;

  /// Positive local option IDs; empty means no positive constraint.
  final List<String> included;

  /// Forbidden local option IDs; empty means no negative constraint.
  final List<String> excluded;
}

/// A selected inclusive interval with at least one endpoint.
final class RangeValue extends SearchValue {
  /// Preserves unilateral constraints without substituting declaration bounds.
  RangeValue({num? min, num? max}) : min = min, max = max {
    if (min == null && max == null) throw ArgumentError('An endpoint is required.');
    _searchBounds(min, max);
  }

  /// Inclusive lower endpoint, absent when unconstrained.
  final num? min;

  /// Inclusive upper endpoint, absent when unconstrained.
  final num? max;
}

/// A typed provider search request with no synthesized field or sort defaults.
final class SourceSearchRequest {
  /// Creates explicit selections and bounded opaque pagination state.
  SourceSearchRequest({
    this.query,
    Map<String, SearchValue> values = const {},
    this.sort,
    Object? continuation,
  }) : values = _captureValues(values),
       continuation = _captureJson(
         continuation,
         'continuation',
         SourceApiV1Limits.maxContinuationBytes,
       ) {
    if (query != null &&
        !SourceApiV1Validation.isBoundedText(
          query!,
          SourceApiV1Limits.maxSearchTextBytes,
          allowEmpty: false,
        )) {
      throw ArgumentError('Query must be nonblank bounded text.');
    }
  }

  /// Optional search text, independently usable without local selections.
  final String? query;

  /// Explicit typed selections keyed by schema-global field ID.
  final Map<String, SearchValue> values;

  /// Optional explicit provider-local ordering.
  final SourceSortSelection? sort;

  /// Opaque provider-owned state for this query/selections/sort flow.
  final Object? continuation;
}

/// One page of provider search results.
final class SourceSearchResult {
  /// Creates a result after validating page and continuation limits.
  SourceSearchResult({
    required List<SourceTitlePreview> items,
    Object? nextContinuation,
  }) : items = _captureSearchItems(items),
       nextContinuation = _captureJson(
         nextContinuation,
         'nextContinuation',
         SourceApiV1Limits.maxContinuationBytes,
       );

  /// Ordered title previews.
  final List<SourceTitlePreview> items;

  /// Opaque state for the next page, or `null` at the end.
  final Object? nextContinuation;
}

/// Explicit positive matching semantics; negatives always forbid matches.
enum PositiveMatchMode {
  /// At least one included option must match.
  any('any'),

  /// Every included option must match.
  all('all');

  const PositiveMatchMode(this.id);

  /// The stable Plugin API identifier.
  final String id;

  /// Resolves an exact Plugin API identifier.
  static PositiveMatchMode? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// Application-owned taxonomy label reference, never a search binding.
sealed class CanonicalOptionReference {
  /// Creates an application-owned canonical label reference.
  const CanonicalOptionReference();
}

/// A canonical genre label.
final class GenreOptionReference extends CanonicalOptionReference {
  /// References the application's canonical translation.
  const GenreOptionReference(this.value);

  /// Canonical genre.
  final TitleGenre value;
}

/// A canonical category label.
final class CategoryOptionReference extends CanonicalOptionReference {
  /// References the application's canonical translation.
  const CategoryOptionReference(this.value);

  /// Canonical category.
  final TitleCategory value;
}

/// A canonical publication status label.
final class StatusOptionReference extends CanonicalOptionReference {
  /// References the application's canonical translation.
  const StatusOptionReference(this.value);

  /// Canonical status.
  final TitleStatus value;
}

/// A canonical title type label.
final class TypeOptionReference extends CanonicalOptionReference {
  /// References the application's canonical translation.
  const TypeOptionReference(this.value);

  /// Canonical type.
  final TitleType value;
}

/// A local option ID with exactly one owner of its display label.
final class ChoiceOption {
  /// Creates a provider-owned label.
  ChoiceOption.local({required this.id, required LocalizedText this.label}) : canonical = null {
    _searchId(id);
  }

  /// Uses a canonical genre label without allowing an override.
  ChoiceOption.genre({required this.id, required TitleGenre value})
    : label = null,
      canonical = GenreOptionReference(value) {
    _searchId(id);
  }

  /// Uses a canonical category label without allowing an override.
  ChoiceOption.category({required this.id, required TitleCategory value})
    : label = null,
      canonical = CategoryOptionReference(value) {
    _searchId(id);
  }

  /// Uses a canonical status label without allowing an override.
  ChoiceOption.status({required this.id, required TitleStatus value})
    : label = null,
      canonical = StatusOptionReference(value) {
    _searchId(id);
  }

  /// Uses a canonical type label without allowing an override.
  ChoiceOption.type({required this.id, required TitleType value})
    : label = null,
      canonical = TypeOptionReference(value) {
    _searchId(id);
  }

  /// Stable field-local option ID used by selections.
  final String id;

  /// Provider-owned label, only for local options.
  final LocalizedText? label;

  /// Strict canonical label reference, only for canonical options.
  final CanonicalOptionReference? canonical;
}

/// Common identity of a typed search declaration, not a presentation hint.
sealed class SearchField {
  /// Creates the shared identity of a typed declaration.
  SearchField({required this.id, required this.label}) {
    _searchId(id);
  }

  /// Stable ID unique across the whole schema.
  final String id;

  /// Localized field label.
  final LocalizedText label;

  /// Optional initial form selection; never implicitly applied to search.
  SearchValue? get defaultValue;
}

/// A text field without numeric or choice parameters.
final class TextField extends SearchField {
  /// Creates a text declaration.
  TextField({required super.id, required super.label, this.defaultValue}) {
    _validateDefault(this);
  }
  @override
  final TextValue? defaultValue;

  /// Reads a validated explicit selection, or `null` when unset.
  TextValue? read(SourceSearchRequest request) => _readSelection(this, request) as TextValue?;
}

/// A numeric field with independently optional inclusive bounds.
final class NumberField extends SearchField {
  /// Creates a finite numeric declaration and validates its optional default.
  NumberField({
    required super.id,
    required super.label,
    num? min,
    num? max,
    this.integerOnly = false,
    this.defaultValue,
  }) : min = min,
       max = max {
    _searchBounds(min, max, integerOnly: integerOnly);
    _validateDefault(this);
  }

  /// Inclusive lower bound when supplied.
  final num? min;

  /// Inclusive upper bound when supplied.
  final num? max;

  /// Restricts bounds and selections to safe integers without rounding.
  final bool integerOnly;
  @override
  final NumberValue? defaultValue;

  /// Reads a validated explicit selection, preserving zero.
  NumberValue? read(SourceSearchRequest request) => _readSelection(this, request) as NumberValue?;
}

/// A boolean field preserving false separately from unset.
final class BooleanField extends SearchField {
  /// Creates a boolean declaration.
  BooleanField({required super.id, required super.label, this.defaultValue});
  @override
  final BooleanValue? defaultValue;

  /// Reads a validated explicit selection, preserving false.
  BooleanValue? read(SourceSearchRequest request) => _readSelection(this, request) as BooleanValue?;
}

/// A single-option field; the application chooses its widget.
final class SingleChoiceField extends SearchField {
  /// Creates a nonempty choice declaration with a valid optional default.
  SingleChoiceField({
    required super.id,
    required super.label,
    required List<ChoiceOption> options,
    this.defaultValue,
  }) : options = _captureList<ChoiceOption>(options, SourceApiV1Limits.maxChoiceOptions) {
    _indexOptions(this.options, _optionIds);
    _validateDefault(this);
  }
  final Set<String> _optionIds = <String>{};

  /// Ordered field-local options, including mixed canonical/local labels.
  final List<ChoiceOption> options;
  @override
  final SingleChoiceValue? defaultValue;

  /// Reads a validated explicit local option, or `null` when unset.
  SingleChoiceValue? read(SourceSearchRequest request) =>
      _readSelection(this, request) as SingleChoiceValue?;
}

/// A positive/negative multiple-choice field.
final class MultiChoiceField extends SearchField {
  /// Creates explicit positive semantics; exclusion is opt-in.
  ///
  /// A declared [defaultValue] must use [defaultPositiveMode] so form
  /// initialization has one meaning. Active selections may use any supported
  /// mode, and an omitted request entry never inherits either default.
  MultiChoiceField({
    required super.id,
    required super.label,
    required List<ChoiceOption> options,
    required this.defaultPositiveMode,
    List<PositiveMatchMode>? positiveModes,
    this.allowExclusion = false,
    this.defaultValue,
  }) : options = _captureList<ChoiceOption>(options, SourceApiV1Limits.maxChoiceOptions),
       positiveModes = _captureList<PositiveMatchMode>(positiveModes ?? [defaultPositiveMode], 2) {
    if (this.positiveModes.isEmpty || !this.positiveModes.contains(defaultPositiveMode)) {
      throw ArgumentError('Default matching mode must be supported.');
    }
    _requireUnique(this.positiveModes, 'positiveModes');
    if (defaultValue != null && defaultValue!.positiveMode != defaultPositiveMode) {
      throw ArgumentError('Declared selection must use the form initialization mode.');
    }
    _indexOptions(this.options, _optionIds);
    _validateDefault(this);
  }
  final Set<String> _optionIds = <String>{};

  /// Ordered field-local options.
  final List<ChoiceOption> options;

  /// Form initialization mode, never synthesized into an active request.
  final PositiveMatchMode defaultPositiveMode;

  /// Ordered modes the user may explicitly select.
  final List<PositiveMatchMode> positiveModes;

  /// Whether negative selections are supported and applied by the provider.
  final bool allowExclusion;
  @override
  final MultiChoiceValue? defaultValue;

  /// Reads validated positive and negative selections, or `null` when unset.
  MultiChoiceValue? read(SourceSearchRequest request) =>
      _readSelection(this, request) as MultiChoiceValue?;
}

/// A selected interval with independently optional inclusive bounds.
final class RangeField extends SearchField {
  /// Validates the numeric domain so consumers need not reconstruct its rules.
  RangeField({
    required super.id,
    required super.label,
    num? min,
    num? max,
    this.integerOnly = false,
    this.defaultValue,
  }) : min = min,
       max = max {
    _searchBounds(min, max, integerOnly: integerOnly);
    _validateDefault(this);
  }

  /// Inclusive lower bound when supplied.
  final num? min;

  /// Inclusive upper bound when supplied.
  final num? max;

  /// Restricts bounds and selected endpoints to safe integers without rounding.
  final bool integerOnly;
  @override
  final RangeValue? defaultValue;

  /// Reads a validated inclusive interval, or `null` when unset.
  RangeValue? read(SourceSearchRequest request) => _readSelection(this, request) as RangeValue?;
}

/// The simple disclosure classification of a search section.
enum SearchSectionKind {
  /// Immediately available fields.
  basic('basic'),

  /// Less commonly used fields.
  advanced('advanced');

  const SearchSectionKind(this.id);

  /// The stable Plugin API identifier.
  final String id;

  /// Resolves an exact Plugin API identifier.
  static SearchSectionKind? fromId(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }
}

/// One ordered section containing ordered fields.
final class SearchSection {
  /// Creates a section; an empty field list is allowed.
  SearchSection({
    required this.id,
    required this.label,
    required this.kind,
    List<SearchField> fields = const [],
  }) : fields = _captureList<SearchField>(fields, SourceApiV1Limits.maxSearchFields) {
    _searchId(id);
  }

  /// Stable schema-local section ID.
  final String id;

  /// Localized section label.
  final LocalizedText label;

  /// Basic or advanced classification, not a widget hint.
  final SearchSectionKind kind;

  /// Fields in author order.
  final List<SearchField> fields;
}

/// Provider-owned immutable local declarations, indexed once at construction.
final class SourceSearchSchema {
  /// Captures ordered declarations and rejects duplicate IDs and aggregate limits.
  SourceSearchSchema({
    List<SearchSection> sections = const [],
    List<SortDefinition> sorts = const [],
  }) : sections = _captureList<SearchSection>(sections, SourceApiV1Limits.maxSearchSections),
       sorts = _captureList<SortDefinition>(sorts, SourceApiV1Limits.maxSearchSorts) {
    final sectionIds = <String>{};
    for (final section in this.sections) {
      if (!sectionIds.add(section.id)) throw ArgumentError('Duplicate section ID.');
      if (_fields.length + section.fields.length > SourceApiV1Limits.maxSearchFields) {
        throw ArgumentError('Too many aggregate fields.');
      }
      for (final field in section.fields) {
        if (_fields.containsKey(field.id)) throw ArgumentError('Duplicate field ID.');
        _fields[field.id] = field;
      }
    }
    for (final sort in this.sorts) {
      if (_sorts.containsKey(sort.id)) throw ArgumentError('Duplicate sort ID.');
      _sorts[sort.id] = sort;
    }
  }

  /// Sections in author order, with no separate placement graph.
  final List<SearchSection> sections;

  /// Provider-local sort definitions with no hidden default.
  final List<SortDefinition> sorts;

  final Map<String, SearchField> _fields = <String, SearchField>{};
  final Map<String, SortDefinition> _sorts = <String, SortDefinition>{};
}

/// Stable reasons for unsupported active selections, not author declarations.
enum SearchSelectionReason {
  /// The selected field is absent from the schema.
  unknownField,

  /// The value variant does not match the field variant.
  wrongType,

  /// A selected endpoint or number exceeds inclusive declaration bounds.
  outOfBounds,

  /// Selected text exceeds the semantic UTF-8 limit.
  textTooLong,

  /// The selected option is not declared by this field.
  unknownOption,

  /// Negative selections were not enabled by the author.
  exclusionDisabled,

  /// The explicit positive matching mode is unsupported by the field.
  unsupportedPositiveMode,

  /// The selected sort is absent from the schema.
  unknownSort,

  /// The sort does not support the selected direction.
  unsupportedDirection,
}

/// A schema-aware selection failure with local identity context.
///
/// Providers may map this to `SourceInvalidRequestException`; declaration
/// `ArgumentError`s must remain author failures. Context is not a wire payload.
final class SearchSelectionException implements Exception {
  /// Creates a stable selection failure without retaining the rejected value.
  const SearchSelectionException(this.reason, {this.fieldId, this.optionId, this.sortId});

  /// The stable validation reason.
  final SearchSelectionReason reason;

  /// The affected schema-local field, when applicable.
  final String? fieldId;

  /// The affected field-local option, when applicable.
  final String? optionId;

  /// The affected provider-local sort, when applicable.
  final String? sortId;
}

/// Validates active selections against immutable, already-valid declarations.
abstract final class SearchSchemaValidator {
  /// Rejects every unsupported active entry without fetching or applying defaults.
  static void validateRequest(SourceSearchSchema schema, SourceSearchRequest request) {
    for (final entry in request.values.entries) {
      final field = schema._fields[entry.key];
      if (field == null) {
        throw SearchSelectionException(SearchSelectionReason.unknownField, fieldId: entry.key);
      }
      validateValue(field, entry.value);
    }
    final selected = request.sort;
    if (selected != null) {
      final sort = schema._sorts[selected.id];
      if (sort == null) {
        throw SearchSelectionException(SearchSelectionReason.unknownSort, sortId: selected.id);
      }
      if (!sort.directions.contains(selected.direction)) {
        throw SearchSelectionException(
          SearchSelectionReason.unsupportedDirection,
          sortId: selected.id,
        );
      }
    }
  }

  /// Validates one active value, without rescanning options or form defaults.
  static void validateValue(SearchField field, SearchValue value) {
    switch (field) {
      case TextField():
        if (value is! TextValue) _wrongType(field);
        if (!SourceApiV1Validation.isBoundedText(
          value.value,
          SourceApiV1Limits.maxSearchTextBytes,
        )) {
          throw SearchSelectionException(SearchSelectionReason.textTooLong, fieldId: field.id);
        }
      case BooleanField():
        if (value is! BooleanValue) _wrongType(field);
      case NumberField():
        if (value is! NumberValue) _wrongType(field);
        _selectedBounds(field, value.value, field.min, field.max, field.integerOnly);
      case RangeField():
        if (value is! RangeValue) _wrongType(field);
        if (value.min != null) {
          _selectedBounds(field, value.min!, field.min, field.max, field.integerOnly);
        }
        if (value.max != null) {
          _selectedBounds(field, value.max!, field.min, field.max, field.integerOnly);
        }
      case SingleChoiceField():
        if (value is! SingleChoiceValue) _wrongType(field);
        _knownOption(field, field._optionIds, value.optionId);
      case MultiChoiceField():
        if (value is! MultiChoiceValue) _wrongType(field);
        if (!field.positiveModes.contains(value.positiveMode)) {
          throw SearchSelectionException(
            SearchSelectionReason.unsupportedPositiveMode,
            fieldId: field.id,
          );
        }
        if (!field.allowExclusion && value.excluded.isNotEmpty) {
          throw SearchSelectionException(
            SearchSelectionReason.exclusionDisabled,
            fieldId: field.id,
          );
        }
        for (final id in value.included) {
          _knownOption(field, field._optionIds, id);
        }
        for (final id in value.excluded) {
          _knownOption(field, field._optionIds, id);
        }
    }
  }
}

void _validateRemoteUri(Uri? value, String name) {
  if (value == null) return;
  if (!SourceApiV1Validation.isRemoteUri(value)) {
    throw ArgumentError.value(value, name, 'must be an absolute HTTP(S) URI');
  }
}

List<T> _validateUnique<T>(List<T> values, String name, int maxLength) {
  final captured = _captureList<T>(values, maxLength);
  _requireUnique(captured, name);
  return captured;
}

void _requireUnique<T>(Iterable<T> values, String name) {
  final seen = <T>{};
  for (final value in values) {
    if (!seen.add(value)) throw ArgumentError.value(value, name, 'contains a duplicate');
  }
}

Map<LocaleTag, List<String>> _validateAlternativeNames(Map<LocaleTag, List<String>> values) {
  final length = values.length;
  if (length < 0 || length > SourceApiV1Limits.maxLocales) {
    throw ArgumentError.value(length, 'altNames', 'contains too many locales');
  }
  final captured = <LocaleTag, List<String>>{};
  var count = 0;
  for (final entry in values.entries) {
    if (values.length != length || count++ >= length) {
      throw ArgumentError('Alternative names changed during capture.');
    }
    if (captured.containsKey(entry.key)) {
      throw ArgumentError('Duplicate alternative-name locale.');
    }
    captured[entry.key] = _validateUnique<String>(
      entry.value,
      'altNames',
      SourceApiV1Limits.maxAlternativeNames,
    );
  }
  if (values.length != length || count != length) {
    throw ArgumentError('Alternative names changed during capture.');
  }
  return UnmodifiableMapView(captured);
}

List<SourceTitlePreview> _validatePreviewItems(
  List<SourceTitlePreview> values,
  String name,
  int maxLength,
) {
  final captured = _captureList<SourceTitlePreview>(values, maxLength);
  _requireUnique(captured.map((preview) => preview.id.value), name);
  return captured;
}

List<SourceHomeSection> _validateHomeSections(List<SourceHomeSection> values) {
  final captured = _captureList<SourceHomeSection>(values, SourceApiV1Limits.maxHomeSections);
  _requireUnique(captured.map((section) => section.id), 'sections');
  return captured;
}

void _searchId(String id) {
  if (!SourceApiV1Validation.isSearchId(id)) throw ArgumentError('Invalid bounded search ID.');
}

void _searchNumber(num value) {
  if (!SourceApiV1Validation.isSearchNumber(value)) throw ArgumentError('Invalid search number.');
}

void _searchBounds(num? min, num? max, {bool integerOnly = false}) {
  if (!SourceApiV1Validation.areOrderedBounds(min, max, integerOnly: integerOnly)) {
    throw ArgumentError('Invalid bounds.');
  }
}

Never _wrongType(SearchField field) =>
    throw SearchSelectionException(SearchSelectionReason.wrongType, fieldId: field.id);

void _selectedBounds(SearchField field, num value, num? min, num? max, bool integerOnly) {
  if (!SourceApiV1Validation.isWithinBounds(value, min, max, integerOnly: integerOnly)) {
    throw SearchSelectionException(SearchSelectionReason.outOfBounds, fieldId: field.id);
  }
}

void _knownOption(SearchField field, Set<String> ids, String id) {
  if (!ids.contains(id)) {
    throw SearchSelectionException(
      SearchSelectionReason.unknownOption,
      fieldId: field.id,
      optionId: id,
    );
  }
}

void _indexOptions(List<ChoiceOption> options, Set<String> ids) {
  if (options.isEmpty) throw ArgumentError('Empty choice options.');
  for (final option in options) {
    if (!ids.add(option.id)) throw ArgumentError('Duplicate option ID.');
  }
}

void _validateChoiceSelections(MultiChoiceValue value) {
  if (value.included.length + value.excluded.length > SourceApiV1Limits.maxChoiceSelections) {
    throw ArgumentError('Too many choice selections.');
  }
  final ids = <String>{};
  for (final collection in [value.included, value.excluded]) {
    for (final id in collection) {
      _searchId(id);
      if (ids.length >= SourceApiV1Limits.maxChoiceSelections || !ids.add(id)) {
        throw ArgumentError('Duplicate, intersecting or excessive choice selections.');
      }
    }
  }
}

void _validateDefault(SearchField field) {
  final value = field.defaultValue;
  if (value == null) return;
  try {
    SearchSchemaValidator.validateValue(field, value);
  } on SearchSelectionException {
    throw ArgumentError('Invalid declaration default for ${field.id}.');
  }
}

SearchValue? _readSelection(SearchField field, SourceSearchRequest request) {
  final value = request.values[field.id];
  if (value != null) SearchSchemaValidator.validateValue(field, value);
  return value;
}

void _validateActiveValue(SearchValue value) {
  if (value is TextValue &&
      !SourceApiV1Validation.isBoundedText(value.value, SourceApiV1Limits.maxSearchTextBytes)) {
    throw ArgumentError('Selected text exceeds its limit.');
  }
}

List<T> _captureList<T>(List<T> values, int maxLength) {
  final length = values.length;
  if (length > maxLength || length < 0) throw ArgumentError('Collection exceeds its limit.');
  final captured = <T>[];
  for (var index = 0; index < length; index++) {
    if (values.length != length) throw ArgumentError('Collection changed during capture.');
    captured.add(values[index]);
  }
  if (values.length != length) throw ArgumentError('Collection changed during capture.');
  return UnmodifiableListView<T>(captured);
}

List<String> _captureIncluded(List<String> included, List<String> excluded) {
  if (included.length + excluded.length > SourceApiV1Limits.maxChoiceSelections) {
    throw ArgumentError('Too many combined choice selections.');
  }
  return _captureList<String>(included, SourceApiV1Limits.maxChoiceSelections - excluded.length);
}

Map<String, SearchValue> _captureValues(Map<String, SearchValue> values) {
  final length = values.length;
  if (length < 0 || length > SourceApiV1Limits.maxSelectedValues) {
    throw ArgumentError('Too many selected fields.');
  }
  final captured = <String, SearchValue>{};
  var count = 0;
  for (final entry in values.entries) {
    if (values.length != length || count++ >= length) {
      throw ArgumentError('Selections changed during capture.');
    }
    _searchId(entry.key);
    _validateActiveValue(entry.value);
    if (captured.containsKey(entry.key)) throw ArgumentError('Duplicate selected field.');
    captured[entry.key] = entry.value;
  }
  if (values.length != length || count != length) {
    throw ArgumentError('Selections changed during capture.');
  }
  return UnmodifiableMapView<String, SearchValue>(captured);
}

List<SourceTitlePreview> _captureSearchItems(List<SourceTitlePreview> items) {
  final captured = _captureList<SourceTitlePreview>(items, SourceApiV1Limits.maxSearchItems);
  _requireUnique(captured.map((item) => item.id.value), 'items');
  return captured;
}

Object? _captureJson(Object? value, String name, int maxBytes) {
  try {
    return BoundedJsonCodec(maxBytes: maxBytes, hardMaxBytes: maxBytes).validateAndCopy(value);
  } on PluginProtocolException {
    throw ArgumentError('$name must be bounded JSON-compatible data.');
  }
}
