import 'dart:convert';
import 'dart:typed_data';

import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_registry.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_v1.dart';
import 'package:test/test.dart';

// Independently computed using Python hashlib and cryptography Ed25519,
// RFC 8032 test seed/public key, and the approved v1 framing. Not emitted by
// the Dart implementation under test.
const _seedHex = '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60';
const _publicKey = '11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo';
const _digest = 'HSFnkGBeGyeDQgZ1uO420uy7Mrk97Ncf8d5XqmO8Rfs';
const _signature =
    'JfMuDxMuY4QRa6AHzco-yYFscaEIWvCQg-2OMWnDnvt5r3JebepqChQdlJw60vtAGPXQj8N8XH3R3UpPd5sHDQ';
const _fingerprint = '21fe31dfa154a261626bf854046fd2271b7bed4b6abe45aa58877ef47f9721b9';
const _manifest =
    '{"manifestVersion":1,"id":"dev.shinga.minimal","name":"Minimal Source","version":"1.0.0","pluginApiVersion":1,"entry":"index.dart"}';
const _entry = 'class SourceProvider extends SourceProviderBase {}';

List<int> _hex(String hex) => [
  for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
];

final List<int> _manifestBytes = utf8.encode(_manifest);
final List<int> _entryBytes = utf8.encode(_entry);
final List<int> _seed = _hex(_seedHex);
final List<int> _golden = utf8.encode(
  '{"signatureVersion":1,"algorithm":"Ed25519","publicKey":"$_publicKey","digest":"$_digest","signature":"$_signature"}',
);

// Registry-only sentinel. A second compiled identity must never resolve to v1.
// No test signature format or fake v2 is added to production.
final class _RegistryOnlyFormat implements SignatureFormat {
  @override
  int get signatureVersion => 17;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Registry lookup must not execute a test-only format.');
}

void main() {
  const service = PluginSigningService();

  test('signer matches independently produced framed digest and Ed25519 signature', () async {
    final signed = await service.sign(
      privateKeySeed: _seed,
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
    );
    expect(signed.toBytes(), _golden);
    expect(signed.keyFingerprint, _fingerprint);

    final result = await service.verify(
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
      signatureBytes: _golden,
      trustedKeys: TrustedPluginKeys.empty,
    );
    expect(result.status, PluginSignerStatus.unknownSigned);
    expect(result.publicKey, _publicKey);
    expect(result.keyFingerprint, _fingerprint);
    expect(result.digest, _digest);
    expect(result.diagnostic, isNull);
  });

  test('default v1 writer keeps frozen bytes and unknown versions fail closed', () async {
    final signed = await service.sign(
      privateKeySeed: _seed,
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
    );
    expect(signed.toBytes(), _golden);
    expect(PluginSigningService.supportedSignatureVersions, contains(1));
    final unregistered =
        PluginSigningService.supportedSignatureVersions.reduce(
          (left, right) => left > right ? left : right,
        ) +
        1;
    await expectLater(
      service.sign(
        privateKeySeed: _seed,
        manifestBytes: _manifestBytes,
        entryPath: 'index.dart',
        entryBytes: _entryBytes,
        signatureVersion: unregistered,
      ),
      throwsArgumentError,
    );
    final verified = await service.verify(
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
      signatureBytes: _golden,
      trustedKeys: productionTrustedPluginKeys,
    );
    expect(verified.status, PluginSignerStatus.unknownSigned);
  });

  test('compiled signature registry rejects duplicate and invalid versions without fallback', () {
    final v1 = SignatureFormatV1();
    final other = _RegistryOnlyFormat();
    final formats = <({int version, SignatureFormat format})>[
      (version: 1, format: v1),
      (version: other.signatureVersion, format: other),
    ];
    final registry = SignatureFormatRegistry(formats);
    formats.clear();
    expect(registry.formatForVersion(1), same(v1));
    expect(registry.formatForVersion(other.signatureVersion), same(other));
    expect(registry.formatForVersion(other.signatureVersion + 1), isNull);
    expect(
      () => registry.supportedVersions.add(other.signatureVersion + 1),
      throwsUnsupportedError,
    );
    expect(
      () => SignatureFormatRegistry([
        (version: 1, format: SignatureFormatV1()),
        (version: 1, format: SignatureFormatV1()),
      ]),
      throwsArgumentError,
    );
    for (final version in [0, -1, 9007199254740992]) {
      expect(
        () => SignatureFormatRegistry([(version: version, format: SignatureFormatV1())]),
        throwsArgumentError,
      );
    }
    expect(
      () => SignatureFormatRegistry([(version: 2, format: SignatureFormatV1())]),
      throwsArgumentError,
    );
  });

  test('generated seed can sign an arbitrary nested portable entry', () async {
    final keys = await service.generateKeyPair();
    expect(keys.privateKeySeed, hasLength(32));
    final manifest = utf8.encode(_manifest.replaceFirst('index.dart', 'src/source.dart'));
    final signed = await service.sign(
      privateKeySeed: keys.privateKeySeed,
      manifestBytes: manifest,
      entryPath: 'src/source.dart',
      entryBytes: _entryBytes,
    );
    expect(signed.publicKey, keys.publicKey);
    final result = await service.verify(
      manifestBytes: manifest,
      entryPath: 'src/source.dart',
      entryBytes: _entryBytes,
      signatureBytes: signed.toBytes(),
      trustedKeys: TrustedPluginKeys.empty,
    );
    expect(result.status, PluginSignerStatus.unknownSigned);
  });

  test('trust is assigned only after proof by the listed key', () async {
    final official = TrustedPluginKeys([
      const TrustedPluginKey(_publicKey, PluginSignerStatus.shingaDeveloper),
    ]);
    final publisher = TrustedPluginKeys([
      const TrustedPluginKey(_publicKey, PluginSignerStatus.trustedPublisher),
    ]);
    Future<PluginSignatureVerification> check(TrustedPluginKeys keys, List<int> signature) =>
        service.verify(
          manifestBytes: _manifestBytes,
          entryPath: 'index.dart',
          entryBytes: _entryBytes,
          signatureBytes: signature,
          trustedKeys: keys,
        );
    expect((await check(official, _golden)).status, PluginSignerStatus.shingaDeveloper);
    expect((await check(publisher, _golden)).status, PluginSignerStatus.trustedPublisher);
    final altered = Map<String, dynamic>.of(
      jsonDecode(utf8.decode(_golden)) as Map<String, dynamic>,
    );
    altered['signature'] = '${_signature.substring(0, _signature.length - 1)}A';
    final tampered = await check(official, utf8.encode(jsonEncode(altered)));
    expect(tampered.status, PluginSignerStatus.invalid);
    expect(tampered.publicKey, isNull);
    expect(tampered.keyFingerprint, isNull);
    expect(tampered.digest, isNull);

    final different = await service.generateKeyPair();
    final otherSignature = await service.sign(
      privateKeySeed: different.privateKeySeed,
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
    );
    expect(
      (await check(official, otherSignature.toBytes())).status,
      PluginSignerStatus.unknownSigned,
    );
    final forged = Map<String, dynamic>.of(otherSignature.toJson());
    forged['publicKey'] = _publicKey;
    expect(
      (await check(official, utf8.encode(jsonEncode(forged)))).status,
      PluginSignerStatus.invalid,
    );
  });

  test('exact manifest, declared path, and entry bytes are bound', () async {
    Future<PluginSignatureVerification> check(List<int> manifest, String path, List<int> entry) =>
        service.verify(
          manifestBytes: manifest,
          entryPath: path,
          entryBytes: entry,
          signatureBytes: _golden,
          trustedKeys: TrustedPluginKeys.empty,
        );
    expect(
      (await check(
        utf8.encode(_manifest.replaceFirst('Minimal', 'minimal')),
        'index.dart',
        _entryBytes,
      )).status,
      PluginSignerStatus.invalid,
    );
    expect(
      (await check(_manifestBytes, 'index.dart', utf8.encode('$_entry '))).diagnostic,
      PluginSignatureDiagnostic.digestMismatch,
    );
    expect(
      (await check(_manifestBytes, 'other.dart', _entryBytes)).diagnostic,
      PluginSignatureDiagnostic.invalidEntryPath,
    );
    expect(
      (await check(
        utf8.encode(_manifest.replaceFirst('index.dart', 'other.dart')),
        'other.dart',
        _entryBytes,
      )).diagnostic,
      PluginSignatureDiagnostic.digestMismatch,
    );
    for (final path in ['../index.dart', r'C:\index.dart', 'con.dart', 'src//index.dart']) {
      expect(
        (await check(_manifestBytes, path, _entryBytes)).diagnostic,
        PluginSignatureDiagnostic.invalidEntryPath,
      );
      await expectLater(
        service.sign(
          privateKeySeed: _seed,
          manifestBytes: _manifestBytes,
          entryPath: path,
          entryBytes: _entryBytes,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'safe message',
            'Invalid or mismatched plugin entry path.',
          ),
        ),
      );
    }
    expect(
      (await check(utf8.encode('{'), 'index.dart', _entryBytes)).diagnostic,
      PluginSignatureDiagnostic.invalidManifest,
    );
    await expectLater(
      service.sign(
        privateKeySeed: _seed,
        manifestBytes: utf8.encode('{'),
        entryPath: 'index.dart',
        entryBytes: _entryBytes,
      ),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.message,
          'safe message',
          'Invalid plugin manifest.',
        ),
      ),
    );
  });

  test('reformatted independent v1 signature metadata retains verified signer', () async {
    final reformatted = utf8.encode('''
  {
    "signature": "$_signature",
    "digest": "$_digest",
    "publicKey": "$_publicKey",
    "algor\\u0069thm": "Ed25519",
    "signatureVersion": 1
  }
''');
    final result = await service.verify(
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
      signatureBytes: reformatted,
      trustedKeys: TrustedPluginKeys([
        const TrustedPluginKey(_publicKey, PluginSignerStatus.shingaDeveloper),
      ]),
    );
    expect(result.status, PluginSignerStatus.shingaDeveloper);
    expect(result.publicKey, _publicKey);
    expect(result.digest, _digest);
    expect(result.keyFingerprint, _fingerprint);
  });

  test('only null signature is unsigned; malformed or unsupported metadata is invalid', () async {
    Future<PluginSignatureVerification> check(List<int>? bytes) => service.verify(
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
      signatureBytes: bytes,
      trustedKeys: TrustedPluginKeys.empty,
    );
    expect((await check(null)).status, PluginSignerStatus.unsigned);
    final base = jsonDecode(utf8.decode(_golden)) as Map<String, dynamic>;
    final unregistered =
        PluginSigningService.supportedSignatureVersions.reduce(
          (left, right) => left > right ? left : right,
        ) +
        1;
    final variants = <List<int>>[
      [],
      utf8.encode('{'),
      utf8.encode('[]'),
      [0xff],
      utf8.encode(
        '${utf8.decode(_golden).substring(0, 1)}"signatureVersion":$unregistered,${utf8.decode(_golden).substring(1)}',
      ),
      utf8.encode(
        utf8
            .decode(_golden)
            .replaceFirst('"algorithm":"Ed25519",', '"algorithm":"Ed25519","algorithm":"Ed25519",'),
      ),
      utf8.encode(
        utf8
            .decode(_golden)
            .replaceFirst(
              '"algorithm":"Ed25519",',
              r'"algorithm":"Ed25519","algor\u0069thm":"Ed25519",',
            ),
      ),
    ];
    for (final change in <Map<String, dynamic>>[
      {...base, 'signatureVersion': unregistered},
      {...base, 'algorithm': 'RSA'},
      {...base}..remove('algorithm'),
      {...base, 'publisher': 'Shinga'},
      {...base, 'digest': 'A$_digest'},
      {...base, 'digest': '$_digest='},
      {...base, 'publicKey': ''},
      {...base, 'signature': _signature.substring(1)},
      {...base, 'signature': null},
    ]) {
      variants.add(utf8.encode(jsonEncode(change)));
    }
    for (final bytes in variants) {
      final result = await check(bytes);
      expect(result.status, PluginSignerStatus.invalid);
      expect(result.diagnostic, PluginSignatureDiagnostic.malformedSignature);
      expect(result.publicKey, isNull);
    }
    final wrongDigest = await check(utf8.encode(jsonEncode({...base, 'digest': _publicKey})));
    expect(wrongDigest.status, PluginSignerStatus.invalid);
    expect(wrongDigest.diagnostic, PluginSignatureDiagnostic.digestMismatch);
  });

  test('registry rejects duplicates and preserves caller collection snapshot', () async {
    final entries = <TrustedPluginKey>[
      const TrustedPluginKey(_publicKey, PluginSignerStatus.shingaDeveloper),
    ];
    final registry = TrustedPluginKeys(entries);
    entries.clear();
    final verified = await service.verify(
      manifestBytes: _manifestBytes,
      entryPath: 'index.dart',
      entryBytes: _entryBytes,
      signatureBytes: _golden,
      trustedKeys: registry,
    );
    expect(verified.status, PluginSignerStatus.shingaDeveloper);
    expect(
      () => TrustedPluginKeys([
        const TrustedPluginKey(_publicKey, PluginSignerStatus.shingaDeveloper),
        const TrustedPluginKey(_publicKey, PluginSignerStatus.trustedPublisher),
      ]),
      throwsArgumentError,
    );
    expect(
      () =>
          TrustedPluginKeys([const TrustedPluginKey(_publicKey, PluginSignerStatus.unknownSigned)]),
      throwsArgumentError,
    );
    expect(
      () => TrustedPluginKeys([
        const TrustedPluginKey('invalid', PluginSignerStatus.trustedPublisher),
      ]),
      throwsArgumentError,
    );
  });

  test('signer leaves inputs intact and rejects invalid seed without disclosing bytes', () async {
    final manifest = Uint8List.fromList(_manifestBytes);
    final entry = Uint8List.fromList(_entryBytes);
    final seed = Uint8List.fromList(_seed);
    await service.sign(
      privateKeySeed: seed,
      manifestBytes: manifest,
      entryPath: 'index.dart',
      entryBytes: entry,
    );
    expect(manifest, _manifestBytes);
    expect(entry, _entryBytes);
    expect(seed, _seed);
    await expectLater(
      service.sign(
        privateKeySeed: [1],
        manifestBytes: manifest,
        entryPath: 'index.dart',
        entryBytes: entry,
      ),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.toString(),
          'message',
          isNot(contains('9d61b19d')),
        ),
      ),
    );
  });
}
