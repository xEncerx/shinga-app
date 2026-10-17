import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Public device signing information, independent of the plugin secrets vault.
final class PluginSigningPublicInfo {
  /// Captures only public key material.
  const PluginSigningPublicInfo(this.publicKey);

  /// Canonical unpadded base64url Ed25519 public key.
  final String publicKey;
}

/// Serializes device signing authority and stores it only in secure storage.
final class PluginSigningIdentity {
  /// Starts single-flight initialization without blocking application startup.
  PluginSigningIdentity({FlutterSecureStorage? secureStorage})
    : _storage =
          secureStorage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              resetOnError: false,
              migrateOnAlgorithmChange: false,
              storageNamespace: 'shinga_plugin_signing',
            ),
          ) {
    _ready = _serialize(_initialize);
    // Startup errors remain observable through every operation, not unhandled
    // asynchronous errors and never an excuse to silently rotate the identity.
    unawaited(_ready.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }

  static const _storageKey = 'plugin_ed25519_signing_identity';
  final FlutterSecureStorage _storage;
  final _signing = const PluginSigningService();
  Future<void> _tail = Future<void>.value();
  late final Future<void> _ready;
  Uint8List? _seed;
  late String _publicKey;
  bool _closed = false;

  Future<T> _serialize<T>(Future<T> Function() action) {
    if (_closed) return Future.error(StateError('Signing identity is closed'));
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _initialize() async {
    final encoded = await _storage.read(key: _storageKey);
    if (encoded == null) {
      final pair = await _signing.generateKeyPair();
      await _store(pair.privateKeySeed);
    } else {
      await _adopt(_decode(encoded));
    }
  }

  Uint8List _decode(String encoded) {
    try {
      final json = jsonDecode(encoded);
      if (json is! Map ||
          json.length != 2 ||
          json['format'] != 'ed25519-seed' ||
          json['seed'] is! String) {
        throw const FormatException();
      }
      final seed = base64Url.decode(base64Url.normalize(json['seed'] as String));
      if (seed.length != 32) throw const FormatException();
      return seed;
    } on Object {
      throw StateError('Signing identity transfer is invalid');
    }
  }

  String _encode(List<int> seed) => jsonEncode({
    'format': 'ed25519-seed',
    'seed': base64Url.encode(seed).replaceAll('=', ''),
  });

  Future<void> _adopt(Uint8List seed) async {
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    final key = await pair.extractPublicKey();
    _seed?.fillRange(0, _seed!.length, 0);
    _seed = seed;
    _publicKey = base64Url.encode(key.bytes).replaceAll('=', '');
  }

  Future<void> _store(Uint8List seed) async {
    await _storage.write(key: _storageKey, value: _encode(seed));
    await _adopt(seed);
  }

  /// Awaits background initialization and returns no private material.
  Future<PluginSigningPublicInfo> readPublicInfo() => _serialize(() async {
    if (_seed == null) await _ready;
    return PluginSigningPublicInfo(_publicKey);
  });

  /// Exports an explicit private transfer; callers must protect the returned text.
  Future<String> exportPrivateTransfer() => _serialize(() async {
    if (_seed == null) await _ready;
    return _encode(_seed!);
  });

  /// Explicitly replaces authority for subsequent exports, including after read failure.
  Future<PluginSigningPublicInfo> importPrivateTransfer(
    String transfer, {
    required bool confirmed,
  }) {
    if (!confirmed) return Future.error(StateError('Signing replacement requires confirmation'));
    final seed = _decode(transfer);
    return _serialize(() async {
      await _store(seed);
      return PluginSigningPublicInfo(_publicKey);
    });
  }

  /// Signs a captured package without exposing its private seed to consumers.
  Future<PluginSignatureData> sign({
    required List<int> manifestBytes,
    required String entryPath,
    required List<int> entryBytes,
  }) {
    final manifest = Uint8List.fromList(manifestBytes);
    final entry = Uint8List.fromList(entryBytes);
    return _serialize(() async {
      // An explicit successful import can repair failed initial secure reads.
      if (_seed == null) await _ready;
      return await _signing.sign(
        privateKeySeed: _seed!,
        manifestBytes: manifest,
        entryPath: entryPath,
        entryBytes: entry,
      );
    });
  }

  /// Drains admitted operations before erasing the in-memory seed.
  Future<void> dispose() async {
    _closed = true;
    await _tail;
    _seed?.fillRange(0, _seed!.length, 0);
    _seed = null;
  }
}
