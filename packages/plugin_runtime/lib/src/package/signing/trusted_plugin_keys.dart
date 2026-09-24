part of 'plugin_signing_service.dart';

/// App-maintained Shinga developer public keys; currently no keys are approved.
const List<String> shingaDeveloperPublicKeys = <String>[];

/// App-maintained third-party publisher public keys; currently none are approved.
const List<String> trustedPublisherPublicKeys = <String>[];

/// Immutable production snapshot built from the two independently owned lists.
final TrustedPluginKeys productionTrustedPluginKeys = TrustedPluginKeys([
  for (final key in shingaDeveloperPublicKeys)
    TrustedPluginKey(key, PluginSignerStatus.shingaDeveloper),
  for (final key in trustedPublisherPublicKeys)
    TrustedPluginKey(key, PluginSignerStatus.trustedPublisher),
]);

/// Verified signer classification, not a code-safety or installation decision.
enum PluginSignerStatus {
  /// The verified signer is an app-listed Shinga developer.
  shingaDeveloper,

  /// The verified signer is an app-listed third-party publisher.
  trustedPublisher,

  /// A valid signature from a key not listed by the application.
  unknownSigned,

  /// No signature bytes were supplied.
  unsigned,

  /// Present signature bytes could not be authenticated.
  invalid,
}

/// A public key and its app-supplied trusted publisher category.
final class TrustedPluginKey {
  /// Describes one app-supplied trusted public key.
  const TrustedPluginKey(this.publicKey, this.status);

  /// Canonical unpadded base64url-encoded Ed25519 public key.
  final String publicKey;

  /// Must be [PluginSignerStatus.shingaDeveloper] or
  /// [PluginSignerStatus.trustedPublisher].
  final PluginSignerStatus status;
}

/// Immutable snapshot of keys supplied by the application.
///
/// No official or publisher keys are bundled until their owners supply them.
final class TrustedPluginKeys {
  /// Copies and validates keys, rejecting duplicates even across categories.
  TrustedPluginKeys(Iterable<TrustedPluginKey> keys) : _statuses = _snapshot(keys);

  /// A caller-supplied empty registry; signed but unlisted keys remain unknown.
  static final TrustedPluginKeys empty = TrustedPluginKeys(const []);

  final Map<String, PluginSignerStatus> _statuses;

  // Called only by PluginSigningService after Ed25519 verification.
  PluginSignerStatus _classify(String publicKey) =>
      _statuses[publicKey] ?? PluginSignerStatus.unknownSigned;

  static Map<String, PluginSignerStatus> _snapshot(Iterable<TrustedPluginKey> keys) {
    final result = <String, PluginSignerStatus>{};
    for (final key in keys) {
      if (key.status != PluginSignerStatus.shingaDeveloper &&
          key.status != PluginSignerStatus.trustedPublisher) {
        throw ArgumentError.value(key.status, 'status', 'Not a trusted category.');
      }
      final encoded = key.publicKey;
      if (decodeSignatureBinary(encoded, 32) == null) {
        throw ArgumentError.value(encoded, 'publicKey', 'Invalid Ed25519 public key.');
      }
      if (result.containsKey(encoded)) {
        throw ArgumentError.value(encoded, 'publicKey', 'Duplicate trusted key.');
      }
      result[encoded] = key.status;
    }
    return Map.unmodifiable(result);
  }
}
