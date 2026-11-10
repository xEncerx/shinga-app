import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/core/failures/app_failure.dart';

part 'source_errors.dart';
part 'source_models.freezed.dart';

/// A source installation identity; reinstalling the same plugin yields a new one.
@freezed
abstract class SourceReference with _$SourceReference {
  /// Captures host identity rather than treating a manifest ID as an installation.
  const factory SourceReference({
    /// Globally unique manifest identity.
    required String pluginId,

    /// Host-owned concrete installation identity.
    required String installationId,
  }) = _SourceReference;
}

/// A title identity always scoped to its originating source installation.
@freezed
abstract class SourceTitleReference with _$SourceTitleReference {
  /// Prevents accidental cross-source title deduplication.
  const factory SourceTitleReference(
    /// Owning source identity.
    SourceReference source,

    /// Source-local title identity.
    String titleId,
  ) = _SourceTitleReference;
}

/// Attribution captured by the runtime after scheduler admission.
@immutable
final class SourceEnvironment {
  /// Identifies the exact executed artifact and settings, never a queued guess.
  const SourceEnvironment({
    required this.source,
    required this.digest,
    required this.settingsRevision,
    required this.locale,
  });

  /// Concrete execution owner.
  final SourceReference source;

  /// Selected exact package digest.
  final String digest;

  /// Actual captured settings revision.
  final int settingsRevision;

  /// Actual captured application locale.
  final LocaleTag locale;
  @override
  bool operator ==(Object other) =>
      other is SourceEnvironment &&
      other.source == source &&
      other.digest == digest &&
      other.settingsRevision == settingsRevision &&
      other.locale.value == locale.value;
  @override
  int get hashCode => Object.hash(source, digest, settingsRevision, locale.value);
}

/// A typed source operation outcome, including optional-method absence.
sealed class SourceResult<T> {
  /// Creates an operation outcome.
  const SourceResult();
}

/// A successful source value with actual execution attribution.
final class SourceSuccess<T> extends SourceResult<T> {
  /// Couples a value to the exact post-admission environment.
  const SourceSuccess(this.value, this.environment);

  /// Validated source-domain result.
  final T value;

  /// Immutable execution environment.
  final SourceEnvironment environment;
}

/// A stable source failure without raw interpreted exceptions or secret data.
final class SourceFailure<T> extends SourceResult<T> {
  /// Preserves unavailable and execution reasons instead of empty success.
  const SourceFailure(this.reason);

  /// Exhaustive recovery state, with any transport text kept diagnostic-only.
  final SourceFailureReason reason;
}

/// An optional operation that the source does not implement.
final class SourceUnsupported<T> extends SourceResult<T> {
  /// Does not misclassify optional absence as a broken source.
  const SourceUnsupported();
}

/// Remote cover metadata, independent of interpreted SDK DTOs.
@freezed
abstract class CatalogCover with _$CatalogCover {
  /// Keeps source-provided URLs without initiating image requests.
  const factory CatalogCover({
    /// Full-resolution remote image.
    Uri? originalUrl,

    /// Reduced-resolution remote image.
    Uri? thumbnailUrl,
  }) = _CatalogCover;
}

/// Compact source metadata carrying its source-scoped identity.
@freezed
abstract class CatalogTitlePreview with _$CatalogTitlePreview {
  /// Captures source-owned metadata without library state.
  const factory CatalogTitlePreview({
    /// Source-scoped stable identity.
    required SourceTitleReference reference,

    /// Localized display title.
    required LocalizedText title,

    /// Optional remote cover.
    CatalogCover? cover,

    /// Optional source-owned publication status.
    LocalizedText? status,
  }) = _CatalogTitlePreview;
}

/// Complete source metadata, deliberately excluding user library state.
final class CatalogTitleDetails {
  /// Owns nested collections so results remain immutable between consumers.
  CatalogTitleDetails({
    required this.preview,
    this.type,
    List<String> altNames = const [],
    this.chapters,
    this.views,
    this.volumes,
    this.favorites,
    this.rating,
    this.scoredBy,
    this.releasedAt,
    this.endedAt,
    List<LocalizedText> genres = const [],
    List<LocalizedText> categories = const [],
    List<String> authors = const [],
    this.description,
  }) : altNames = List<String>.unmodifiable(altNames),
       genres = List.unmodifiable(genres),
       categories = List.unmodifiable(categories),
       authors = List.unmodifiable(authors);

  /// Shared compact metadata and identity.
  final CatalogTitlePreview preview;

  /// Source-owned title type.
  final LocalizedText? type;

  /// Ordered alternative display names without locale grouping.
  final List<String> altNames;

  /// Source chapter count.
  final int? chapters;

  /// Source view count.
  final int? views;

  /// Source volume count.
  final int? volumes;

  /// Source favorite count.
  final int? favorites;

  /// Source rating value.
  final double? rating;

  /// Number of source ratings.
  final int? scoredBy;

  /// Source publication start.
  final DateTime? releasedAt;

  /// Source publication end.
  final DateTime? endedAt;

  /// Ordered source genre labels.
  final List<LocalizedText> genres;

  /// Ordered source category labels.
  final List<LocalizedText> categories;

  /// Source author names.
  final List<String> authors;

  /// Localized source description.
  final LocalizedText? description;
}

/// Semantic home grouping; custom groups remain local to their source.
enum CatalogHomeKind {
  /// Source recommendations.
  recommended,

  /// Recent source activity.
  latest,

  /// Source popularity.
  popular,

  /// Source trends.
  trending,

  /// Source-specific grouping excluded from global home.
  custom,
}

/// Source-local presentation metadata, not UI implementation.
enum CatalogHomeLayout {
  /// Horizontal presentation.
  carousel,

  /// Grid presentation.
  grid,
}

/// One ordered home section with immutable source-scoped items.
final class CatalogHomeSection {
  /// Preserves source order and presentation locally.
  CatalogHomeSection({
    required this.id,
    required this.title,
    required this.kind,
    required this.layout,
    required List<CatalogTitlePreview> items,
  }) : items = List.unmodifiable(items);

  /// Source-local section identity.
  final String id;

  /// Localized section label.
  final LocalizedText title;

  /// Aggregation semantics.
  final CatalogHomeKind kind;

  /// Source-local layout.
  final CatalogHomeLayout layout;

  /// Ordered source items.
  final List<CatalogTitlePreview> items;
}

/// Ordered source home content.
final class CatalogHome {
  /// Captures sections without rearranging or combining them.
  CatalogHome(List<CatalogHomeSection> sections) : sections = List.unmodifiable(sections);

  /// Ordered sections.
  final List<CatalogHomeSection> sections;
}

/// An explicitly selected ordering direction.
enum CatalogSortDirection {
  /// Ascending order.
  ascending,

  /// Descending order.
  descending,
}

/// Positive semantics for a multiple-choice selection.
enum CatalogPositiveMode {
  /// At least one positive option.
  any,

  /// All positive options.
  all,
}

/// Typed active selections; absent fields remain unset rather than defaulted.
sealed class CatalogSearchValue {
  /// Creates a typed active value.
  const CatalogSearchValue();
}

/// Explicit text selection, including empty text.
final class CatalogTextValue extends CatalogSearchValue {
  /// Preserves an explicit text value.
  const CatalogTextValue(this.value);

  /// Selected text.
  final String value;
}

/// Explicit numeric selection, including zero.
final class CatalogNumberValue extends CatalogSearchValue {
  /// Preserves a finite number for boundary validation.
  const CatalogNumberValue(this.value);

  /// Selected numeric value.
  final num value;
}

/// Explicit boolean selection, including false.
final class CatalogBooleanValue extends CatalogSearchValue {
  /// Preserves false separately from absence.
  const CatalogBooleanValue(this.value);

  /// Selected boolean value.
  final bool value;
}

/// One field-local option identity.
final class CatalogSingleChoiceValue extends CatalogSearchValue {
  /// Uses identity rather than a localized label.
  const CatalogSingleChoiceValue(this.optionId);

  /// Selected option identity.
  final String optionId;
}

/// Positive and negative option identities with explicit matching semantics.
final class CatalogMultiChoiceValue extends CatalogSearchValue {
  /// Owns both sets before any queued operation can observe caller mutation.
  CatalogMultiChoiceValue({
    required this.positiveMode,
    List<String> included = const [],
    List<String> excluded = const [],
  }) : included = List.unmodifiable(included),
       excluded = List.unmodifiable(excluded);

  /// Explicit positive matching mode.
  final CatalogPositiveMode positiveMode;

  /// Included option identities.
  final List<String> included;

  /// Excluded option identities.
  final List<String> excluded;
}

/// An inclusive range with independently optional endpoints.
final class CatalogRangeValue extends CatalogSearchValue {
  /// Does not synthesize missing endpoints from declaration bounds.
  const CatalogRangeValue({this.min, this.max});

  /// Inclusive lower constraint.
  final num? min;

  /// Inclusive upper constraint.
  final num? max;
}

/// An explicit local sort selection.
@freezed
abstract class CatalogSortSelection with _$CatalogSortSelection {
  /// Requires a direction instead of inferring a default.
  const factory CatalogSortSelection(
    /// Source-local sort identity.
    String id,

    /// Selected direction.
    CatalogSortDirection direction,
  ) = _CatalogSortSelection;
}

/// Fixed local search inputs; pagination authority is intentionally absent.
final class CatalogSearchInput {
  /// Captures query, explicit selections and optional ordering.
  CatalogSearchInput({this.query, Map<String, CatalogSearchValue> values = const {}, this.sort})
    : values = Map.unmodifiable(values);

  /// Optional nonblank query.
  final String? query;

  /// Active typed selections, not implicit defaults.
  final Map<String, CatalogSearchValue> values;

  /// Explicit local ordering.
  final CatalogSortSelection? sort;
}

/// Typed field classification for a source-owned search declaration.
enum CatalogSearchFieldKind {
  /// Free text.
  text,

  /// Finite number.
  number,

  /// Explicit boolean.
  boolean,

  /// One local option.
  singleChoice,

  /// Positive/negative local options.
  multiChoice,

  /// Inclusive interval.
  range,
}

/// A field-local option with a source-owned label.
@freezed
abstract class CatalogChoiceOption with _$CatalogChoiceOption {
  /// Keeps option identity independent of its display label.
  const factory CatalogChoiceOption(
    /// Local option identity.
    String id,

    /// Localized source label.
    LocalizedText label,
  ) = _CatalogChoiceOption;
}

/// Immutable form metadata; the profile adapter owns schema validation rules.
final class CatalogSearchField {
  /// Captures validated declarations without leaking an SDK DTO to consumers.
  CatalogSearchField({
    required this.id,
    required this.label,
    required this.kind,
    this.defaultValue,
    this.min,
    this.max,
    this.integerOnly = false,
    List<CatalogChoiceOption> options = const [],
    this.allowExclusion = false,
    this.defaultPositiveMode,
    List<CatalogPositiveMode> positiveModes = const [],
  }) : options = List.unmodifiable(options),
       positiveModes = List.unmodifiable(positiveModes);

  /// Schema-global field identity.
  final String id;

  /// Source-owned label.
  final LocalizedText label;

  /// Typed declaration category.
  final CatalogSearchFieldKind kind;

  /// Form initialization only, never an active-request fallback.
  final CatalogSearchValue? defaultValue;

  /// Optional inclusive lower domain bound.
  final num? min;

  /// Optional inclusive upper domain bound.
  final num? max;

  /// Whether numeric values must be integral.
  final bool integerOnly;

  /// Ordered field-local options.
  final List<CatalogChoiceOption> options;

  /// Whether negative options are supported.
  final bool allowExclusion;

  /// Initial form matching mode, not an implicit request selection.
  final CatalogPositiveMode? defaultPositiveMode;

  /// Supported explicit positive modes.
  final List<CatalogPositiveMode> positiveModes;
}

/// One ordered group of source-owned search fields.
final class CatalogSearchSection {
  /// Preserves declaration order and basic/advanced disclosure.
  CatalogSearchSection({
    required this.id,
    required this.label,
    required this.advanced,
    required List<CatalogSearchField> fields,
  }) : fields = List.unmodifiable(fields);

  /// Local section identity.
  final String id;

  /// Localized group label.
  final LocalizedText label;

  /// Whether the source classifies this as advanced.
  final bool advanced;

  /// Ordered fields.
  final List<CatalogSearchField> fields;
}

/// A source-local sort declaration without hidden defaults.
final class CatalogSortDefinition {
  /// Captures supported directions in author order.
  CatalogSortDefinition(this.id, this.label, List<CatalogSortDirection> directions)
    : directions = List.unmodifiable(directions);

  /// Local sort identity.
  final String id;

  /// Localized sort label.
  final LocalizedText label;

  /// Explicitly supported directions.
  final List<CatalogSortDirection> directions;
}

/// A source-owned form schema attributed separately by its operation outcome.
final class CatalogSearchSchema {
  /// Captures ordered declarations independent of SDK protocol version.
  CatalogSearchSchema({
    required List<CatalogSearchSection> sections,
    required List<CatalogSortDefinition> sorts,
  }) : sections = List.unmodifiable(sections),
       sorts = List.unmodifiable(sorts);

  /// Ordered form sections.
  final List<CatalogSearchSection> sections;

  /// Explicit source-local sort declarations.
  final List<CatalogSortDefinition> sorts;
}

/// Current state of one source load, including unavailable sources and failures.
final class SourceLoadState<T> {
  /// Retains source identity while individual operations settle incrementally.
  const SourceLoadState({required this.source, required this.loading, this.result});

  /// Concrete source installation.
  final SourceReference source;

  /// Whether this source still has unfinished work.
  final bool loading;

  /// Last explicit outcome, absent only before its first completion.
  final SourceResult<T>? result;
}

/// One source's accumulated search flow; continuation authority remains private.
final class SourceSearchState {
  /// Owns accumulated items without discarding earlier pages on failure.
  SourceSearchState({
    required this.source,
    required List<CatalogTitlePreview> items,
    required this.loading,
    required this.hasMore,
    this.failure,
    this.environment,
  }) : items = List.unmodifiable(items);

  /// Concrete source installation.
  final SourceReference source;

  /// Successful items from this flow in source page order.
  final List<CatalogTitlePreview> items;

  /// Whether one page is currently pending.
  final bool loading;

  /// Whether the flow has an initial or continuation page to request.
  final bool hasMore;

  /// Last failed request; successful siblings and pages remain available.
  final SourceFailure<void>? failure;

  /// Actual attribution of the last successful page.
  final SourceEnvironment? environment;
}
