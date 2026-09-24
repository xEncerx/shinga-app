import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/signing/signature_encoding.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_registry.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_v1.dart';
import 'package:plugin_runtime/src/package/signing/signature_metadata.dart';

part 'trusted_plugin_keys.dart';

/// An Ed25519 key pair returned to its caller; the service retains neither key.
final class PluginSigningKeyPair {
  PluginSigningKeyPair._({required List<int> privateKeySeed, required this.publicKey})
    : privateKeySeed = Uint8List.fromList(privateKeySeed);

  /// Caller-owned 32-byte Ed25519 seed; protect and store it outside this API.
  final Uint8List privateKeySeed;

  /// Canonical unpadded base64url public key.
  final String publicKey;
}

/// Version-specific, serializable `signature.json` contents.
abstract interface class PluginSignatureData {
  /// The exact compiled signature format used to create these bytes.
  int get signatureVersion;

  /// Canonical unpadded base64url signing public key.
  String get publicKey;

  /// Canonical unpadded base64url signed content digest.
  String get digest;

  /// Canonical unpadded base64url signature.
  String get signature;

  /// SHA-256 fingerprint of the signing public key.
  String get keyFingerprint;

  /// Serializable version-specific metadata.
  Map<String, Object> toJson();

  /// Canonical UTF-8 encoding of the version-specific metadata.
  List<int> toBytes();
}

/// A stable reason for a failed verification, without key material or file data.
enum PluginSignatureDiagnostic {
  /// The manifest is invalid or not supported by the protocol parser.
  invalidManifest,

  /// The entry path is unsafe or differs from the manifest declaration.
  invalidEntryPath,

  /// Signature metadata violates the strict format-specific schema.
  malformedSignature,

  /// The framed content digest differs from the signed claim.
  digestMismatch,

  /// Ed25519 verification of the claimed digest failed.
  signatureMismatch,
}

/// Verification and publisher classification for exact source bytes.
final class PluginSignatureVerification {
  const PluginSignatureVerification._(
    this.status, {
    this.diagnostic,
    this.publicKey,
    this.keyFingerprint,
    this.digest,
  });

  factory PluginSignatureVerification._invalid(PluginSignatureDiagnostic reason) =>
      PluginSignatureVerification._(PluginSignerStatus.invalid, diagnostic: reason);

  /// Authentication outcome; trusted categories require verified signatures.
  final PluginSignerStatus status;

  /// The diagnostic for an invalid result; null otherwise.
  final PluginSignatureDiagnostic? diagnostic;

  /// Only populated after successful cryptographic verification.
  final String? publicKey;

  /// SHA-256 hex fingerprint of the verified public key, or null.
  final String? keyFingerprint;

  /// Base64url digest of verified content, or null.
  final String? digest;

  /// No signature file was provided.
  static const unsigned = PluginSignatureVerification._(PluginSignerStatus.unsigned);
}

/// Signs and verifies exact manifest/entry bytes without file or key storage.
final class PluginSigningService {
  /// Creates a stateless signing service.
  const PluginSigningService();

  static final SignatureFormatRegistry _formats = SignatureFormatRegistry([
    (version: 1, format: SignatureFormatV1()),
  ]);

  /// Exact compiled signature versions; the v1 writer remains the default.
  static Set<int> get supportedSignatureVersions => _formats.supportedVersions;

  /// Generates a fresh raw 32-byte Ed25519 seed and its public key.
  Future<PluginSigningKeyPair> generateKeyPair() async {
    final pair = await Ed25519().newKeyPair();
    final seed = await pair.extractPrivateKeyBytes();
    final publicKey = await pair.extractPublicKey();
    return PluginSigningKeyPair._(
      privateKeySeed: seed,
      publicKey: encodeSignatureBinary(publicKey.bytes),
    );
  }

  /// Signs exact bytes of the manifest and the explicitly identified entry.
  ///
  /// [privateKeySeed] is a raw 32-byte Ed25519 seed. Unsupported exact
  /// [signatureVersion], malformed manifest, unsafe paths, and mismatched
  /// declared entry throw safe [ArgumentError]s. Callers own bounded reads.
  Future<PluginSignatureData> sign({
    required List<int> privateKeySeed,
    required List<int> manifestBytes,
    required String entryPath,
    required List<int> entryBytes,
    int signatureVersion = 1,
  }) async {
    final format = _formats.formatForVersion(signatureVersion);
    if (format == null) {
      throw ArgumentError.value(
        signatureVersion,
        'signatureVersion',
        'Unsupported signature version.',
      );
    }
    if (privateKeySeed.length != 32) {
      throw ArgumentError('Ed25519 private key seed must be 32 bytes.');
    }
    final pathError = _validateManifestAndPath(manifestBytes, entryPath);
    if (pathError != null) {
      throw ArgumentError(
        pathError == PluginSignatureDiagnostic.invalidManifest
            ? 'Invalid plugin manifest.'
            : 'Invalid or mismatched plugin entry path.',
      );
    }
    return await format.sign(privateKeySeed, manifestBytes, entryPath, entryBytes);
  }

  /// Verifies signature metadata against the exact signed source bytes.
  ///
  /// Only `null` means unsigned. Unknown versions, malformed metadata and
  /// altered signatures are invalid; trust is checked only after verification.
  Future<PluginSignatureVerification> verify({
    required List<int> manifestBytes,
    required String entryPath,
    required List<int> entryBytes,
    required List<int>? signatureBytes,
    required TrustedPluginKeys trustedKeys,
  }) async {
    if (signatureBytes == null) return PluginSignatureVerification.unsigned;
    final metadata = parseSignatureMetadata(signatureBytes);
    if (metadata == null) {
      return PluginSignatureVerification._invalid(PluginSignatureDiagnostic.malformedSignature);
    }
    final version = metadata['signatureVersion'];
    final format = version is int ? _formats.formatForVersion(version) : null;
    if (format == null) {
      return PluginSignatureVerification._invalid(PluginSignatureDiagnostic.malformedSignature);
    }
    final data = format.parse(metadata);
    if (data == null) {
      return PluginSignatureVerification._invalid(PluginSignatureDiagnostic.malformedSignature);
    }
    final pathError = _validateManifestAndPath(manifestBytes, entryPath);
    if (pathError != null) return PluginSignatureVerification._invalid(pathError);

    final digest = await format.contentDigest(manifestBytes, entryPath, entryBytes);
    if (!_sameBytes(digest, data.digest)) {
      return PluginSignatureVerification._invalid(PluginSignatureDiagnostic.digestMismatch);
    }
    final verified = await Ed25519().verify(
      digest,
      signature: Signature(
        data.signature,
        publicKey: SimplePublicKey(data.publicKey, type: KeyPairType.ed25519),
      ),
    );
    if (!verified) {
      return PluginSignatureVerification._invalid(PluginSignatureDiagnostic.signatureMismatch);
    }
    final publicKey = encodeSignatureBinary(data.publicKey);
    return PluginSignatureVerification._(
      trustedKeys._classify(publicKey),
      publicKey: publicKey,
      keyFingerprint: _fingerprint(data.publicKey),
      digest: encodeSignatureBinary(digest),
    );
  }
}

PluginSignatureDiagnostic? _validateManifestAndPath(List<int> manifestBytes, String entryPath) {
  if (PluginEntryPath.tryParse(entryPath) == null) {
    return PluginSignatureDiagnostic.invalidEntryPath;
  }
  final String source;
  try {
    source = utf8.decode(manifestBytes, allowMalformed: false);
  } on FormatException {
    return PluginSignatureDiagnostic.invalidManifest;
  }
  final parsed = const PluginManifestParser().parse(
    source.startsWith('\uFEFF') ? source.substring(1) : source,
  );
  if (!parsed.isSuccess) return PluginSignatureDiagnostic.invalidManifest;
  return parsed.manifest!.entry.value == entryPath
      ? null
      : PluginSignatureDiagnostic.invalidEntryPath;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

String _fingerprint(List<int> publicKey) => Sha256()
    .toSync()
    .hashSync(publicKey)
    .bytes
    .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
    .join();
