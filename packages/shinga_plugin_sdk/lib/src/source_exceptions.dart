/// Reports that an optional provider operation is unsupported.
final class SourceUnsupportedException implements Exception {
  /// Creates the typed unsupported outcome.
  const SourceUnsupportedException();
}

/// Reports that a provider-local resource does not exist.
final class SourceNotFoundException implements Exception {
  /// Creates the typed missing-resource outcome.
  const SourceNotFoundException();
}

/// Reports that a provider request is semantically invalid.
final class SourceInvalidRequestException implements Exception {
  /// Creates the typed invalid-request outcome.
  const SourceInvalidRequestException();
}

/// Reports a temporary provider outage.
final class SourceTemporarilyUnavailableException implements Exception {
  /// Creates the typed temporary-outage outcome.
  const SourceTemporarilyUnavailableException();
}

/// Reports that a provider rate limit prevented completion.
final class SourceRateLimitedException implements Exception {
  /// Creates the typed rate-limit outcome.
  const SourceRateLimitedException();
}
