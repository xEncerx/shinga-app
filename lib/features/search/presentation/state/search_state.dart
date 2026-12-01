part of 'search_controller.dart';

/// Displayed dataset, editing text and explicitly applied filter selections.
@freezed
abstract class SearchViewState with _$SearchViewState {
  /// Captures one editing and execution snapshot.
  const factory SearchViewState({
    /// Current editable text.
    @Default('') String query,

    /// Query used for the displayed dataset.
    String? executedQuery,

    /// Executed input, or null when history is displayed.
    CatalogSearchInput? input,

    /// Explicitly applied field selections.
    @Default({}) Map<String, CatalogSearchValue> appliedValues,

    /// Explicitly applied ordering, if any.
    CatalogSortSelection? appliedSort,

    /// Current source snapshots.
    @Default([]) List<SourceSearchState> results,

    /// History in the active scope.
    @Default([]) List<SearchHistoryEntry> history,

    /// Replacement generation.
    @Default(0) int dataset,

    /// Whether the previous session is draining.
    @Default(false) bool replacing,

    /// Failure to start the selected dataset.
    AppFailure? failure,

    /// Failure of a history operation, independent of the active search.
    AppFailure? historyFailure,
  }) = _SearchViewState;

  const SearchViewState._();

  /// Whether this dataset can be captured in history.
  bool get settled =>
      input != null &&
      !replacing &&
      failure == null &&
      results.isNotEmpty &&
      results.every((s) => !s.loading && s.failure == null);
}
