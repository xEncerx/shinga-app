/// A settings failure with a stable, non-sensitive [code].
final class SourceSettingsException implements Exception {
  /// Creates an operation failure.
  const SourceSettingsException(this.code);

  /// One of `settings.unknown_id` and `settings.invalid_type`.
  final String code;
}
