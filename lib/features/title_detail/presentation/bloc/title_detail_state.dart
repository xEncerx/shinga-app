part of 'title_detail_cubit.dart';

/// The address used to open a title's details.
sealed class TitleDetailTarget {
  const TitleDetailTarget();

  /// Addresses a title from a plugin preview.
  const factory TitleDetailTarget.source(SourceTitleReference reference) = SourceTitleDetailTarget;

  /// Addresses a saved title by its library UUID.
  const factory TitleDetailTarget.saved(String id) = SavedTitleDetailTarget;
}

/// A title address within one plugin installation.
final class SourceTitleDetailTarget extends TitleDetailTarget {
  /// Creates a source title address.
  const SourceTitleDetailTarget(this.reference);

  /// The source installation and its title ID.
  final SourceTitleReference reference;
}

/// A saved title address independent of plugin availability.
final class SavedTitleDetailTarget extends TitleDetailTarget {
  /// Creates a saved title address.
  const SavedTitleDetailTarget(this.id);

  /// The library membership UUID.
  final String id;
}

/// Immutable effective metadata, independent of personal editing state.
final class TitleDetailMetadata {
  TitleDetailMetadata._(this.sourceDetails, this._saved);

  /// Original source metadata before overrides.
  final CatalogTitleDetails sourceDetails;
  final LibraryMetadata? _saved;

  /// Reads a typed effective field.
  T? value<T>(LibraryField<T> field) =>
      _saved == null ? field.sourceValue(sourceDetails) : _saved.value(field);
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
final class TitleDetailState extends Equatable {
  const TitleDetailState._(
    this._ratingIntent, {
    this.status = TitleDetailStatus.initial,
    this.data,
    this.error,
    this.bookmarks = const [],
    this.bookmarksLoading = true,
    this.bookmarksError,
    this.ratingError,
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
  }) => TitleDetailState._(
    identical(ratingIntent, _unchanged) ? _ratingIntent : ratingIntent as _RatingIntent?,
    status: status ?? this.status,
    data: identical(data, _unchanged) ? this.data : data as TitleDetailData?,
    error: identical(error, _unchanged) ? this.error : error as AppFailure?,
    bookmarks: bookmarks ?? this.bookmarks,
    bookmarksLoading: bookmarksLoading ?? this.bookmarksLoading,
    bookmarksError: identical(bookmarksError, _unchanged)
        ? this.bookmarksError
        : bookmarksError as AppFailure?,
    ratingError: identical(ratingError, _unchanged) ? this.ratingError : ratingError as AppFailure?,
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
  ];
}
