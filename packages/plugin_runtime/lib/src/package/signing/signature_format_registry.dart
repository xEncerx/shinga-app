import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/signing/plugin_signing_service.dart';

/// A compiled, version-specific signature codec and content binding.
abstract interface class SignatureFormat {
  /// The exact version this compiled format owns.
  int get signatureVersion;

  /// Signs the format-specific content digest.
  Future<PluginSignatureData> sign(
    List<int> privateKeySeed,
    List<int> manifestBytes,
    String entryPath,
    List<int> entryBytes,
  );

  /// Parses this format's exact metadata, or rejects malformed content.
  ({List<int> publicKey, List<int> digest, List<int> signature})? parse(
    Map<String, dynamic> metadata,
  );

  /// Computes this format's domain-separated digest over the exact file bytes.
  Future<List<int>> contentDigest(List<int> manifestBytes, String entryPath, List<int> entryBytes);
}

/// Immutable exact-version lookup of compiled signature formats.
final class SignatureFormatRegistry {
  /// Rejects invalid identities and duplicate compiled registrations.
  SignatureFormatRegistry(Iterable<({int version, SignatureFormat format})> registrations) {
    final byVersion = <int, SignatureFormat>{};
    for (final registration in registrations) {
      final version = registration.version;
      if (version <= 0 || version > PluginProtocolLimits.maxJsSafeInteger) {
        throw ArgumentError.value(
          version,
          'signatureVersion',
          'must be a positive JS-safe integer',
        );
      }
      if (registration.format.signatureVersion != version) {
        throw ArgumentError.value(version, 'formats', 'does not match the codec version');
      }
      if (byVersion.containsKey(version)) {
        throw ArgumentError.value(version, 'formats', 'contains a duplicate signature version');
      }
      byVersion[version] = registration.format;
    }
    _byVersion = Map.unmodifiable(byVersion);
    supportedVersions = Set.unmodifiable(_byVersion.keys);
  }

  late final Map<int, SignatureFormat> _byVersion;

  /// Exact compiled versions, derived from registered formats.
  late final Set<int> supportedVersions;

  /// Returns only the compiled format matching [version], without fallback.
  SignatureFormat? formatForVersion(int version) => _byVersion[version];
}
