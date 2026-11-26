import 'package:d4rt/d4rt.dart';

part 'source_exceptions.g.dart';
part 'source_exceptions.native_graph.g.dart';

/// Reports that an optional provider operation is unsupported.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceUnsupportedException implements Exception {
  /// Creates the typed unsupported outcome.
  const SourceUnsupportedException();
}

/// Reports that a provider-local resource does not exist.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceNotFoundException implements Exception {
  /// Creates the typed missing-resource outcome.
  const SourceNotFoundException();
}

/// Reports that a provider request is semantically invalid.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceInvalidRequestException implements Exception {
  /// Creates the typed invalid-request outcome.
  const SourceInvalidRequestException();
}

/// Reports a temporary provider outage.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceTemporarilyUnavailableException implements Exception {
  /// Creates the typed temporary-outage outcome.
  const SourceTemporarilyUnavailableException();
}

/// Reports that a provider rate limit prevented completion.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceRateLimitedException implements Exception {
  /// Creates the typed rate-limit outcome.
  const SourceRateLimitedException();
}
