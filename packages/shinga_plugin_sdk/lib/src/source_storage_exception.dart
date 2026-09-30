/// A storage failure with a stable, non-sensitive [code].
final class SourceStorageException implements Exception {
  /// Creates an operation failure.
  const SourceStorageException(this.code);

  /// The safe storage or capability denial code.
  final String code;
}
