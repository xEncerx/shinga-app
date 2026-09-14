import 'package:shinga_plugin_sdk/src/source_models.dart';

/// Capability-free context exposed by prerelease Plugin API v1.
final class SourceContext {
  /// Creates the empty context until typed capabilities ship in a later milestone.
  const SourceContext();
}

/// Base contract implemented by one plugin entry `SourceProvider`.
abstract class SourceProviderBase {
  /// Creates a provider with the singleton capability-free context.
  const SourceProviderBase();

  static const SourceContext _context = SourceContext();

  /// The capability-free context shared by prerelease API-v1 providers.
  SourceContext get context => _context;

  /// Declares this provider's search capabilities.
  Future<SourceSearchSchema> getSearchSchema();

  /// Searches this provider using typed filters and opaque pagination state.
  Future<SourceSearchResult> search(SourceSearchRequest request);

  /// Loads complete provider metadata for [id].
  Future<SourceTitleDetails> getTitle(SourceTitleId id);

  /// Loads provider home content when supported.
  Future<SourceHome> getHome() async => throw const SourceUnsupportedException();

  /// Resolves an initial reader URL when supported.
  Future<Uri> getInitialReadUrl(SourceTitleId id) async {
    throw const SourceUnsupportedException();
  }
}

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
