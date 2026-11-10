part of 'source_home_controller.dart';

/// Keeps last good sections while refresh is running or fails.
@freezed
abstract class SourceHomeState with _$SourceHomeState {
  /// Captures the latest operation separately from retained content.
  const factory SourceHomeState({
    /// Last successfully loaded source sections.
    CatalogHome? home,

    /// Last settled operation outcome.
    SourceResult<CatalogHome>? result,

    /// Whether the latest operation failed unexpectedly.
    @Default(false) bool unexpectedFailure,

    /// Whether the refresh future is pending.
    @Default(true) bool loading,

    /// One-shot partial-refresh failure notification.
    @Default(0) int notice,
  }) = _SourceHomeState;
}
