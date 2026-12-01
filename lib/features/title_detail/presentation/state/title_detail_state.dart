part of 'title_detail_controller.dart';

/// Immutable effective metadata, independent of personal editing state.
final class TitleDetailMetadata {
  TitleDetailMetadata._(this.sourceDetails, this._saved);

  /// Original source metadata before overrides.
  final CatalogTitleDetails sourceDetails;
  final LibraryMetadata? _saved;

  /// Whether the effective metadata belongs to a saved library entry.
  bool get isSaved => _saved != null;

  /// Reads a typed effective field.
  T? value<T>(LibraryField<T> field, LocaleTag locale) =>
      _saved == null ? field.sourceValue(sourceDetails, locale) : _saved.value(field, locale);

  /// A language-labelled title, without fallback to another source language.
  String? titleForLanguage(LocaleTag locale) {
    final edit = _saved?.override(LibraryField.title);
    if (edit != null && !edit.isInherited) return edit.value;
    final values = sourceDetails.preview.title.values;
    final exact = values[locale];
    if (exact != null) return exact;
    for (final entry in values.entries) {
      if (entry.key.language == locale.language) return entry.value;
    }
    return null;
  }
}

/// Title metadata with optional committed saved user state.
final class TitleDetailData {
  /// Uses unsaved source metadata.
  TitleDetailData.source(CatalogTitleDetails details)
    : metadata = TitleDetailMetadata._(details, null),
      entry = null;

  /// Retains metadata identity across personal-only commits.
  TitleDetailData.saved(LibraryEntry this.entry, {TitleDetailMetadata? previous})
    : metadata = identical(previous?._saved, entry.metadata)
          ? previous!
          : TitleDetailMetadata._(entry.snapshot.details, entry.metadata);

  /// Metadata shared by isolated presentation selectors.
  final TitleDetailMetadata metadata;

  /// Saved membership, or null for source-only data.
  final LibraryEntry? entry;

  /// Original source metadata before user overrides.
  CatalogTitleDetails get sourceDetails => metadata.sourceDetails;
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
  const _RatingIntent(this.membershipId, this.value, {this.committedRevision});

  final String membershipId;
  final int? value;
  final int? committedRevision;

  _RatingIntent committed(int revision) =>
      _RatingIntent(membershipId, value, committedRevision: revision);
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
    this.bookmarksError,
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

  /// Last dictionary observation failure.
  final AppFailure? bookmarksError;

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
    Object? bookmarksError = _unchanged,
    Object? ratingIntent = _unchanged,
    Object? ratingError = _unchanged,
    TitleMutationState? mutation,
  }) => _TitleDetailState(
    identical(ratingIntent, _unchanged) ? _ratingIntent : ratingIntent as _RatingIntent?,
    status: status ?? this.status,
    data: identical(data, _unchanged) ? this.data : data as TitleDetailData?,
    error: identical(error, _unchanged) ? this.error : error as AppFailure?,
    bookmarks: bookmarks == null ? this.bookmarks : List.unmodifiable(bookmarks),
    bookmarksLoading: bookmarksLoading ?? this.bookmarksLoading,
    bookmarksError: identical(bookmarksError, _unchanged)
        ? this.bookmarksError
        : bookmarksError as AppFailure?,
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
    bookmarksError,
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
    super.bookmarksError,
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
