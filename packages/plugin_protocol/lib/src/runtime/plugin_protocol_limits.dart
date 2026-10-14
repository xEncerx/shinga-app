/// Hard ceilings shared by inspection and invocation validation.
abstract final class PluginProtocolLimits {
  /// Largest integer represented exactly by JavaScript-compatible JSON consumers.
  static const int maxJsSafeInteger = 9007199254740991;

  /// Maximum serialized invocation input bytes, inclusive.
  static const int maxInputBytes = 256 * 1024;

  /// Maximum serialized invocation output bytes, inclusive.
  static const int maxOutputBytes = 256 * 1024;

  /// Maximum captured input payload bytes after retained transport framing.
  static const int maxInvocationInputBytes = maxInputBytes - 1268;

  /// Maximum captured output payload bytes after retained transport framing.
  static const int maxInvocationOutputBytes = maxOutputBytes - 23;

  /// Maximum JSON container nesting below the root, inclusive.
  static const int maxJsonDepth = 32;

  /// Maximum JSON values and containers visited, inclusive.
  static const int maxJsonNodes = 10000;

  /// Maximum request/result payload container depth, with root at depth zero.
  ///
  /// Same-binary transport retains the effective API payload depth independently
  /// of general JSON and native storage framing. Scalars do not add a container.
  static const int maxInvocationPayloadDepth = 31;

  /// Maximum entries in one list or map, inclusive.
  static const int maxCollectionLength = 1000;

  /// Maximum UTF-8 bytes in one JSON string or object key, inclusive.
  static const int maxStringBytes = 64 * 1024;

  /// Maximum UTF-8 bytes in an invocation identifier, inclusive.
  static const int maxIdentifierBytes = 128;
}
