part of 'plugin_signing_service.dart';

/// App-maintained Shinga developer public keys; currently no keys are approved.
const List<String> shingaDeveloperPublicKeys = <String>[
  'AIs7bEGAH1oi561BCrVfCHbMqSXEWt8gdKwmAo3D-ZU',
];

/// App-maintained third-party publisher public keys; currently none are approved.
const List<String> trustedPublisherPublicKeys = <String>[];

/// Immutable production snapshot built from the two independently owned lists.
final TrustedPluginKeys productionTrustedPluginKeys = TrustedPluginKeys([
  for (final key in shingaDeveloperPublicKeys)
    TrustedPluginKey(key, PluginPublisherTrust.shingaDeveloper),
  for (final key in trustedPublisherPublicKeys)
    TrustedPluginKey(key, PluginPublisherTrust.trustedPublisher),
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

/// Classifications that exist only after successful signature verification.
enum PluginAuthenticatedSigner {
  /// A verified app-listed Shinga developer.
  shingaDeveloper(PluginSignerStatus.shingaDeveloper),

  /// A verified app-listed third-party publisher.
  trustedPublisher(PluginSignerStatus.trustedPublisher),

  /// A verified key not listed by the application.
  unknownSigned(PluginSignerStatus.unknownSigned);

  const PluginAuthenticatedSigner(this.status);

  /// The public verification disposition of this authenticated signer.
  final PluginSignerStatus status;
}

/// App-configured categories containing only actually trusted publishers.
enum PluginPublisherTrust {
  /// App-listed Shinga developers.
  shingaDeveloper(PluginAuthenticatedSigner.shingaDeveloper),

  /// App-listed third-party publishers.
  trustedPublisher(PluginAuthenticatedSigner.trustedPublisher);

  const PluginPublisherTrust(this.signer);

  /// The authenticated classification assigned only after verification.
  final PluginAuthenticatedSigner signer;
}

/// A public key and its app-supplied trusted publisher category.
final class TrustedPluginKey {
  /// Describes one app-supplied trusted public key.
  const TrustedPluginKey(this.publicKey, this.trust);

  /// Canonical unpadded base64url-encoded Ed25519 public key.
  final String publicKey;

  /// The app-supplied trusted publisher category.
  final PluginPublisherTrust trust;
}

/// Immutable snapshot of keys supplied by the application.
///
/// No official or publisher keys are bundled until their owners supply them.
final class TrustedPluginKeys {
  /// Copies and validates keys, rejecting duplicates even across categories.
  TrustedPluginKeys(Iterable<TrustedPluginKey> keys) : _statuses = _snapshot(keys);

  /// A caller-supplied empty registry; signed but unlisted keys remain unknown.
  static final TrustedPluginKeys empty = TrustedPluginKeys(const []);

  final Map<String, PluginPublisherTrust> _statuses;

  // Called only by PluginSigningService after Ed25519 verification.
  PluginAuthenticatedSigner _classify(String publicKey) =>
      _statuses[publicKey]?.signer ?? PluginAuthenticatedSigner.unknownSigned;

  static Map<String, PluginPublisherTrust> _snapshot(Iterable<TrustedPluginKey> keys) {
    final result = <String, PluginPublisherTrust>{};
    for (final key in keys) {
      final encoded = key.publicKey;
      if (decodeSignatureBinary(encoded, 32) == null) {
        throw ArgumentError.value(encoded, 'publicKey', 'Invalid Ed25519 public key.');
      }
      if (result.containsKey(encoded)) {
        throw ArgumentError.value(encoded, 'publicKey', 'Duplicate trusted key.');
      }
      result[encoded] = key.trust;
    }
    return Map.unmodifiable(result);
  }
}
