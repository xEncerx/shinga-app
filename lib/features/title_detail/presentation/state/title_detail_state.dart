part of 'title_detail_controller.dart';

/// Differences from the displayed fields, not from an intervening sync.
final class ProgressDelta {
  /// Empty text clears a previously populated field; an absent field is untouched.
  ProgressDelta(
    Progress baseline, {
    required String chapter,
    required String volume,
    required String url,
  }) : chapter = chapter == baseline.chapter ? null : chapter,
       volume = volume == baseline.volume ? null : volume,
       url = url == (baseline.url ?? '') ? null : (value: url.isEmpty ? null : url);

  /// Raw changed chapter.
  final String? chapter;

  /// Raw changed volume.
  final String? volume;

  /// Explicit URL set or clear.
  final ({String? value})? url;

  /// Whether saving would be redundant.
  bool get isEmpty => chapter == null && volume == null && url == null;
}

/// Immutable effective metadata, independent of personal editing state.
final class TitleDetailMetadata {
  TitleDetailMetadata._(this.sourceDetails, this._saved, this.entryId);

  /// Owner for published custom artwork.
  final String? entryId;

  /// Original source metadata before overrides.
  final Snapshot sourceDetails;
  final EntryMetadata? _saved;

  /// Whether the effective metadata belongs to a saved library entry.
  bool get isSaved => _saved != null;

  /// Reads a typed effective field.
  T? value<T extends Object>(MetadataField<T> field, LocaleTag locale) => _saved == null
      ? field.sourceValue(sourceDetails, locale.value)
      : _saved.value(field, locale.value);

  /// Complete, distinct alternatives in display order, including translations.
  List<String> names(LocaleTag locale) {
    final names = <String>{
      ...?value(MetadataField.alternativeTitles, locale),
      if (_saved?.override(MetadataField.title).isInherited ?? true)
        ...sourceDetails.title.values.values,
    }..remove(value(MetadataField.title, locale));
    return names.toList(growable: false);
  }
}

/// Title metadata with optional committed saved user state.
final class TitleDetailData {
  /// Uses unsaved source metadata.
  TitleDetailData.source(Snapshot details)
    : metadata = TitleDetailMetadata._(details, null, null),
      entry = null;

  /// Retains metadata identity across personal-only commits.
  TitleDetailData.saved(LibraryEntry this.entry, {TitleDetailMetadata? previous})
    : metadata = identical(previous?._saved, entry.metadata)
          ? previous!
          : TitleDetailMetadata._(entry.snapshot, entry.metadata, entry.id);

  /// Metadata shared by isolated presentation selectors.
  final TitleDetailMetadata metadata;

  /// Saved membership, or null for source-only data.
  final LibraryEntry? entry;

  /// Original source metadata before user overrides.
  Snapshot get sourceDetails => metadata.sourceDetails;
}

/// The current stage of source acquisition.
enum TitleDetailStatus {
  /// No title has been requested.
  initial,

  /// A load or refresh is running.
  loading,

  /// Title data is available.
  loaded,

  /// The last source operation failed.
  failure,
}

const _unchanged = Object();

final class _RatingIntent {
  const _RatingIntent(this.target, this.value, [this.commit]);
  final EntryTarget target;
  final int? value;
  final EntryPosition? commit;

  bool pendingAt(LibraryEntry entry) {
    final token = commit;
    return target.id == entry.target.id &&
        target.binding == entry.target.binding &&
        (token == null || token.stream == entry.position.stream && !entry.position.includes(token));
  }
}

/// Independently selectable source, dictionary, and personal editing state.
sealed class TitleDetailState extends Equatable {
  const TitleDetailState._(
    this._ratingIntent, {
    this.status = TitleDetailStatus.initial,
    this.data,
    this.error,
    this.bookmarks = const [],
    this.bookmarksLoading = true,
    this.deletion,
    this.blocked,
    this.conflict,
    this.ratingError,
    this.mutation = const TitleMutation$Idle(),
  });

  /// Source request status.
  final TitleDetailStatus status;

  /// Details retained during refresh and refresh failures.
  final TitleDetailData? data;

  /// Last source or observation failure.
  final AppFailure? error;

  /// Live persisted bookmark dictionary.
  final List<LibraryBookmark> bookmarks;

  /// Whether the first dictionary projection is pending.
  final bool bookmarksLoading;

  /// Exact current selection, including verified pending additions.
  final DeletionSelection? deletion;

  /// Unavailable source action due to pending or ambiguous membership.
  final Membership? blocked;

  /// Published collision, including when displaying a specific saved UUID.
  final SourceKey? conflict;

  final _RatingIntent? _ratingIntent;

  /// Whether the displayed rating is a not-yet-observed intent.
  bool get ratingPending => _ratingIntent != null;

  /// Last rating publication failure.
  final AppFailure? ratingError;

  /// Active modal mutation, independent of refresh and rating.
  final TitleMutationState mutation;

  /// Personal rating with the latest local intent taking precedence.
  int? get displayedRating => ratingPending ? _ratingIntent!.value : data?.entry?.userState.rating;

  /// Replaces independent state without clearing unrelated failures or data.
  TitleDetailState copyWith({
    TitleDetailStatus? status,
    Object? data = _unchanged,
    Object? error = _unchanged,
    List<LibraryBookmark>? bookmarks,
    bool? bookmarksLoading,
    Object? deletion = _unchanged,
    Object? blocked = _unchanged,
    Object? conflict = _unchanged,
    Object? ratingIntent = _unchanged,
    Object? ratingError = _unchanged,
    TitleMutationState? mutation,
  }) => _TitleDetailState(
    identical(ratingIntent, _unchanged) ? _ratingIntent : ratingIntent as _RatingIntent?,
    status: status ?? this.status,
    data: identical(data, _unchanged) ? this.data : data as TitleDetailData?,
    error: identical(error, _unchanged) ? this.error : error as AppFailure?,
    bookmarks: bookmarks ?? this.bookmarks,
    bookmarksLoading: bookmarksLoading ?? this.bookmarksLoading,
    deletion: identical(deletion, _unchanged) ? this.deletion : deletion as DeletionSelection?,
    blocked: identical(blocked, _unchanged) ? this.blocked : blocked as Membership?,
    conflict: identical(conflict, _unchanged) ? this.conflict : conflict as SourceKey?,
    ratingError: identical(ratingError, _unchanged) ? this.ratingError : ratingError as AppFailure?,
    mutation: mutation ?? this.mutation,
  );

  @override
  List<Object?> get props => [
    status,
    data,
    error,
    bookmarks,
    bookmarksLoading,
    deletion,
    blocked,
    conflict,
    _ratingIntent,
    ratingError,
    mutation,
  ];
}

final class _TitleDetailState extends TitleDetailState {
  const _TitleDetailState(
    super._ratingIntent, {
    super.status,
    super.data,
    super.error,
    super.bookmarks,
    super.bookmarksLoading,
    super.deletion,
    super.blocked,
    super.conflict,
    super.ratingError,
    super.mutation,
  }) : super._();
}

/// State of one membership-bound modal mutation.
sealed class TitleMutationState extends Equatable {
  const TitleMutationState(this.session);

  /// Identity of the dialog that initiated this operation.
  final Object? session;

  @override
  List<Object?> get props => [session];
}

/// No modal mutation has started.
final class TitleMutation$Idle extends TitleMutationState {
  /// Creates an idle state.
  const TitleMutation$Idle() : super(null);
}

/// A dialog mutation is running.
final class TitleMutation$Pending extends TitleMutationState {
  /// Associates pending work with its dialog session.
  const TitleMutation$Pending(super.session);
}

/// The dialog mutation committed.
final class TitleMutation$Success extends TitleMutationState {
  /// Associates success with its initiating dialog.
  const TitleMutation$Success(super.session);
}

/// A dialog mutation failed.
final class TitleMutation$Failure extends TitleMutationState {
  /// Retains a safe failure for the initiating dialog.
  const TitleMutation$Failure(super.session, this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [session, failure];
}
