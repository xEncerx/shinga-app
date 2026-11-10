part of 'search_schema_controller.dart';

/// Current schema acquisition outcome.
@freezed
abstract class SearchSchemaState with _$SearchSchemaState {
  /// Creates a loading or completed snapshot.
  const factory SearchSchemaState({
    /// Whether acquisition is pending.
    @Default(true) bool loading,

    /// Typed outcome when acquisition completes.
    SourceResult<CatalogSearchSchema>? result,

    /// Whether acquisition failed unexpectedly.
    @Default(false) bool unexpected,
  }) = _SearchSchemaState;
}
