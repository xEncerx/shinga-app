import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/signing/plugin_signing_service.dart';
import 'package:plugin_runtime/src/package/signing/signature_encoding.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_registry.dart';

/// Owns the frozen signature.json v1 schema and content digest.
///
/// Register a new format rather than changing this version's framing.
final class SignatureFormatV1 implements SignatureFormat {
  /// The exact signature format version owned by this codec.
  @override
  int get signatureVersion => 1;

  /// Signs the v1 domain-separated digest using Ed25519.
  @override
  Future<PluginSignatureData> sign(
    List<int> privateKeySeed,
    List<int> manifestBytes,
    String entryPath,
    List<int> entryBytes,
  ) async {
    // Capture the seed before digest completion suspends this operation. Content
    // is fed synchronously to the hash sink and is not retained across awaits.
    final seed = Uint8List.fromList(privateKeySeed);
    final digest = await contentDigest(manifestBytes, entryPath, entryBytes);
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    final signature = await Ed25519().sign(digest, keyPair: pair);
    return _SignatureDataV1(
      publicKey: Uint8List.fromList((await pair.extractPublicKey()).bytes),
      digest: Uint8List.fromList(digest),
      signature: Uint8List.fromList(signature.bytes),
    );
  }

  /// Accepts the five v1 fields with exact types and canonical base64url values.
  @override
  PluginSignatureData? parse(
    Map<String, dynamic> decoded,
  ) {
    if (decoded.length != 5 ||
        decoded['signatureVersion'] != 1 ||
        decoded['signatureVersion'] is! int ||
        decoded['algorithm'] != 'Ed25519' ||
        decoded['publicKey'] is! String ||
        decoded['digest'] is! String ||
        decoded['signature'] is! String) {
      return null;
    }
    final publicKey = decodeSignatureBinary(decoded['publicKey'] as String, 32);
    final digest = decodeSignatureBinary(decoded['digest'] as String, 32);
    final signature = decodeSignatureBinary(decoded['signature'] as String, 64);
    if (publicKey == null || digest == null || signature == null) return null;
    return _SignatureDataV1(publicKey: publicKey, digest: digest, signature: signature);
  }

  /// Hashes exactly the frozen v1 framed bytes, without copying the contents.
  @override
  Future<List<int>> contentDigest(
    List<int> manifestBytes,
    String entryPath,
    List<int> entryBytes,
  ) async {
    final sink = Sha256().newHashSink()..add(utf8.encode('shinga.plugin.content.v1\u0000'));
    _addFile(sink, pluginManifestPath, manifestBytes);
    _addFile(sink, entryPath, entryBytes);
    sink.close();
    return (await sink.hash()).bytes;
  }
}

final class _SignatureDataV1 implements PluginSignatureData {
  _SignatureDataV1({
    required Uint8List publicKey,
    required Uint8List digest,
    required Uint8List signature,
  }) : publicKey = publicKey.asUnmodifiableView(),
       digest = digest.asUnmodifiableView(),
       signature = signature.asUnmodifiableView() {
    if (publicKey.length != 32 || digest.length != 32 || signature.length != 64) {
      throw ArgumentError('Invalid Ed25519 signature data');
    }
  }

  @override
  int get signatureVersion => 1;

  @override
  final Uint8List publicKey;

  @override
  final Uint8List digest;

  @override
  final Uint8List signature;

  @override
  late final String keyFingerprint = Sha256()
      .toSync()
      .hashSync(publicKey)
      .bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();

  @override
  Map<String, Object> toJson() => {
    'signatureVersion': 1,
    'algorithm': 'Ed25519',
    'publicKey': encodeSignatureBinary(publicKey),
    'digest': encodeSignatureBinary(digest),
    'signature': encodeSignatureBinary(signature),
  };

  @override
  List<int> toBytes() => utf8.encode(jsonEncode(toJson()));
}

void _addFile(HashSink sink, String name, List<int> content) {
  final path = utf8.encode(name);
  _addLength(sink, path.length);
  sink.add(path);
  _addLength(sink, content.length);
  sink.add(content);
}

void _addLength(HashSink sink, int length) {
  final bytes = ByteData(8)..setUint64(0, length);
  sink.add(bytes.buffer.asUint8List());
}
