part of 'home_feed_controller.dart';

/// Whole-feed states without per-source presentation blocks.
enum HomeFeedStatus {
  /// Initial or replacement loading.
  loading,

  /// No sources are installed.
  noSources,

  /// Every usable source lacks a home.
  unsupported,

  /// Successful sources contain no titles.
  empty,

  /// No successful source could load.
  failed,

  /// At least one title is available.
  content,
}

/// Stable random selection plus semantic combined groups.
@freezed
abstract class HomeFeedState with _$HomeFeedState {
  /// Publishes an immutable feed snapshot.
  const factory HomeFeedState({
    /// Whole-screen condition.
    @Default(HomeFeedStatus.loading) HomeFeedStatus status,

    /// At most thirty source/title references.
    @Default([]) List<CatalogTitlePreview> carousel,

    /// At most thirty random titles per group, balanced across available sources.
    @Default({}) Map<CatalogHomeKind, List<CatalogTitlePreview>> groups,

    /// Most recent partial failure, if any.
    SourceFailureReason? partialFailure,

    /// Monotonic notification identity.
    @Default(0) int notice,
  }) = _HomeFeedState;
}
