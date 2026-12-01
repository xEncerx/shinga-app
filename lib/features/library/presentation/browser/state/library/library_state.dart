part of 'library_controller.dart';

/// Value identity of an applied SQL query, independent of object allocation.
typedef LibraryQueryIdentity = ({String bookmarkId, String text, String locale, LibrarySort sort});

/// A coherent read target, including the desired rather than last loaded limit.
final class LibraryTabRequest {
  /// Captures immutable intent so late reads cannot acquire newer intent.
  const LibraryTabRequest({required this.query, required this.dataRevision, required this.limit});

  /// All values that affect the selected SQL prefix.
  final LibraryQueryIdentity query;

  /// Conservative native invalidation revision when this read was requested.
  final int dataRevision;

  /// Desired coherent prefix size, retained when an expansion fails.
  final int limit;
}

/// Last successful prefix and its freshness, retained by identity during work.
final class LibraryTabData {
  /// Keeps successful results distinct from unqueried or failed initial reads.
  const LibraryTabData({required this.page, required this.request, required this.dataset});

  /// Committed SQL prefix, never a list reconstructed by a loading transition.
  final LibraryPage page;

  /// Query, revision and successfully loaded limit of this prefix.
  final LibraryTabRequest request;

  /// Rearms the pager for replacements, including same-length results.
  final int dataset;
}

/// A visited tab's mutually exclusive read lifecycle.
sealed class LibraryTabState extends Equatable {
  /// Allows only the declared coherent lifecycle variants.
  const LibraryTabState();

  @override
  List<Object?> get props => [data, request];

  /// Last successful data, absent until a query actually succeeds.
  LibraryTabData? get data;

  /// Current target, including a failed expansion's retry size.
  LibraryTabRequest? get request;

  /// Retained committed content for narrow UI selectors.
  LibraryPage? get page => data?.page;

  /// Successfully loaded size, never a failed expansion's desired size.
  int get loadedLimit => data?.request.limit ?? 0;

  /// Desired prefix for current intent.
  int get requestedLimit => request?.limit ?? 40;

  /// Stable pager identity across loading and failure transitions.
  int get dataset => data?.dataset ?? 0;

  /// Whether this tab is awaiting its current read.
  bool get loading => this is LibraryTabLoading;

  /// Failure gates automatic paging without replacing retained content.
  AppFailure? get error => switch (this) {
    LibraryTabFailure(:final failure) => failure,
    _ => null,
  };

  /// Determines freshness without treating unqueried as successful empty.
  bool isCurrent(LibraryQueryIdentity query, int revision) =>
      request?.query == query && request?.dataRevision == revision;
}

/// A visited tab that has no completed query or active read.
final class LibraryTabInitial extends LibraryTabState {
  /// Represents cancelled initial work without pretending it returned empty.
  const LibraryTabInitial();

  @override
  LibraryTabData? get data => null;

  @override
  LibraryTabRequest? get request => null;
}

/// A current read with optional previously successful content.
final class LibraryTabLoading extends LibraryTabState {
  /// Retains [data] without copying its title list.
  const LibraryTabLoading({required this.request, this.data});

  @override
  final LibraryTabRequest request;

  @override
  final LibraryTabData? data;
}

/// A successful prefix, including a genuinely queried empty result.
final class LibraryTabReady extends LibraryTabState {
  /// Publishes one coherent committed prefix.
  const LibraryTabReady(this.data);

  @override
  final LibraryTabData data;

  @override
  LibraryTabRequest get request => data.request;
}

/// A failed current target with optional last successful content.
final class LibraryTabFailure extends LibraryTabState {
  /// Keeps the failed target available for explicit retry.
  const LibraryTabFailure({required this.request, required this.failure, this.data});

  @override
  final LibraryTabRequest request;

  /// Snackbar/pager failure, not a second completer error channel.
  final AppFailure failure;

  @override
  List<Object?> get props => [data, request, failure];

  @override
  final LibraryTabData? data;
}

/// Dictionary subscription lifecycle, independent of title-read failures.
enum LibraryBookmarksStatus {
  /// Startup has not yet been requested.
  initial,

  /// The dictionary watch is awaiting its first result or recovery.
  loading,

  /// One retry owns cancellation of the failed watch before replacement.
  recovering,

  /// The dictionary watch has supplied current bookmarks.
  ready,

  /// Explicit retry must restore the failed dictionary subscription.
  failure,
}

/// Narrowly selectable dictionary, applied controls and visited-tab lifecycles.
sealed class LibraryState extends Equatable {
  /// Creates state before the explicit startup event subscribes.
  const LibraryState._({
    this.bookmarks = const [],
    this.bookmarksStatus = LibraryBookmarksStatus.initial,
    this.activeId,
    this.tabs = const {},
    this.text = '',
    this.locale = 'en',
    this.sort = const LibraryUpdatedSort(),
    this.dataRevision = 0,
    this.error,
    this.errorSequence = 0,
  });

  /// Database order, without synthetic tabs.
  final List<LibraryBookmark> bookmarks;

  /// Owns dictionary retry policy rather than an independent mutable flag.
  final LibraryBookmarksStatus bookmarksStatus;

  /// Stable active UUID, preserved by dictionary reorder.
  final String? activeId;

  /// Only visited bookmarks have states; hidden values retain their identity.
  final Map<String, LibraryTabState> tabs;

  /// Applied normalized search, shared across tabs.
  final String text;

  /// Applied display locale.
  final String locale;

  /// Applied global SQL ordering.
  final LibrarySort sort;

  /// Conservative invalidation revision; hidden tabs become stale lazily.
  final int dataRevision;

  /// Latest snackbar effect, separate from retained tab content.
  final AppFailure? error;

  /// Distinguishes repeated failures without rebuilding unaffected tabs.
  final int errorSequence;

  /// Captures SQL value identity without changing the application query API.
  LibraryQueryIdentity queryFor(String id) =>
      (bookmarkId: id, text: text, locale: locale, sort: sort);

  /// Preserves unchanged dictionaries, tabs and successful data by identity.
  LibraryState copyWith({
    List<LibraryBookmark>? bookmarks,
    LibraryBookmarksStatus? bookmarksStatus,
    String? activeId,
    bool clearActive = false,
    Map<String, LibraryTabState>? tabs,
    String? text,
    String? locale,
    LibrarySort? sort,
    int? dataRevision,
    AppFailure? error,
    int? errorSequence,
  }) => _LibraryState(
    bookmarks: bookmarks == null ? this.bookmarks : List.unmodifiable(bookmarks),
    bookmarksStatus: bookmarksStatus ?? this.bookmarksStatus,
    activeId: clearActive ? null : activeId ?? this.activeId,
    tabs: tabs == null ? this.tabs : Map.unmodifiable(tabs),
    text: text ?? this.text,
    locale: locale ?? this.locale,
    sort: sort ?? this.sort,
    dataRevision: dataRevision ?? this.dataRevision,
    error: error ?? this.error,
    errorSequence: errorSequence ?? this.errorSequence,
  );

  @override
  List<Object?> get props => [
    bookmarks,
    bookmarksStatus,
    activeId,
    tabs,
    text,
    locale,
    sort,
    dataRevision,
    error,
    errorSequence,
  ];
}

final class _LibraryState extends LibraryState {
  const _LibraryState({
    super.bookmarks,
    super.bookmarksStatus,
    super.activeId,
    super.tabs,
    super.text,
    super.locale,
    super.sort,
    super.dataRevision,
    super.error,
    super.errorSequence,
  }) : super._();
}
