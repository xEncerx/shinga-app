/// Storage ceilings shared by authors, native ingress, and durable quota planning.
///
/// Each boundary enforces these independently so a bypass of author validation
/// cannot enlarge the installation namespace or an individual command.
abstract final class PluginStorageLimits {
  /// Maximum logical UTF-8 key bytes, preserving provider-local identities.
  static const int maxKeyBytes = 128;

  /// Maximum serialized JSON bytes per value before persistence admission.
  static const int maxValueBytes = 32 * 1024;

  /// Maximum mutations in one atomic command to bound planning work.
  static const int maxBatchOperations = 64;

  /// Maximum keys in the final installation namespace.
  static const int maxNamespaceKeys = 1024;

  /// Maximum combined logical key and encoded value bytes in the final namespace.
  static const int maxNamespaceBytes = 1024 * 1024;
}
