import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_registry.dart';
import 'package:plugin_runtime/src/package/signing/signature_format_v1.dart';
import 'package:test/test.dart';

// Independently computed using Node.js crypto SHA-256 and Ed25519,
// RFC 8032 test seed/public key, and the approved v1 framing. Not emitted by
// the Dart implementation under test.
const _seedHex = '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60';
const _publicKey = '11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo';
const _digest = 'LeHgonGHHgWrin68ThpquH5CojjgT6Xncn_QeAkcosk';
const _signature =
    '3EhflwPg3EWk1Lo8wv_HA4mDPuClhVtPlWqdmACzla0EaLC6-gHE0D7kMbFz3vVO0aOIu9vj3B_PzPp8nHKCBg';
const _fingerprint = '21fe31dfa154a261626bf854046fd2271b7bed4b6abe45aa58877ef47f9721b9';
const _manifest =
    '{"manifestVersion":1,"id":"dev.example.minimal","name":"Minimal Source","version":"1.0.0","pluginApiVersion":">=1.0.0 <2.0.0","entry":"index.dart"}';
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

  test('input mutation while signing cannot change the admitted seed or bytes', () async {
    final seed = Uint8List.fromList(_seed);
    final manifest = Uint8List.fromList(_manifestBytes);
    final entry = Uint8List.fromList(_entryBytes);
    final pending = service.sign(
      privateKeySeed: seed,
      manifestBytes: manifest,
      entryPath: 'index.dart',
      entryBytes: entry,
    );
    seed.fillRange(0, seed.length, 0);
    manifest.fillRange(0, manifest.length, 0);
    entry.fillRange(0, entry.length, 0);
    final signed = await pending;
    expect(signed.toBytes(), _golden);
    expect(signed.keyFingerprint, _fingerprint);
    for (final bytes in [signed.publicKey, signed.digest, signed.signature]) {
      expect(() => bytes[0] ^= 1, throwsUnsupportedError);
      expect(
        () => bytes.buffer.asUint8List()[0] ^= 1,
        throwsUnsupportedError,
      );
    }
    final json = signed.toJson();
    json['digest'] = 'changed';
    final serialized = signed.toBytes();
    serialized.fillRange(0, serialized.length, 0);
    expect(signed.toBytes(), _golden);
    expect(signed.keyFingerprint, _fingerprint);
  });

  test('verification captures metadata and content before its first suspension', () async {
    final manifest = Uint8List.fromList(_manifestBytes);
    final entry = Uint8List.fromList(_entryBytes);
    final metadata = Uint8List.fromList(_golden);
    final pending = service.verify(
      manifestBytes: manifest,
      entryPath: 'index.dart',
      entryBytes: entry,
      signatureBytes: metadata,
      trustedKeys: TrustedPluginKeys([
        const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
      ]),
    );
    manifest.fillRange(0, manifest.length, 0);
    entry.fillRange(0, entry.length, 0);
    metadata.fillRange(0, metadata.length, 0);
    final result = await pending;
    expect(result, isA<PluginAuthenticatedSignature>());
    final authenticated = result as PluginAuthenticatedSignature;
    expect(authenticated.signer, PluginAuthenticatedSigner.shingaDeveloper);
    expect(authenticated.publicKey, _publicKey);
    expect(authenticated.digest, _digest);
    expect(authenticated.keyFingerprint, _fingerprint);
  });

  test('manifest decoding is shared but BOM and whitespace remain signed bytes', () async {
    final bom = <int>[0xef, 0xbb, 0xbf, ..._manifestBytes];
    for (final bytes in [bom, utf8.encode(' $_manifest\n')]) {
      final result = await service.verify(
        manifestBytes: bytes,
        entryPath: 'index.dart',
        entryBytes: _entryBytes,
        signatureBytes: _golden,
        trustedKeys: TrustedPluginKeys.empty,
      );
      expect(result, isA<PluginInvalidSignature>());
      expect(
        (result as PluginInvalidSignature).diagnostic,
        PluginSignatureDiagnostic.digestMismatch,
      );
    }
    for (final bytes in <List<int>>[
      [0xef, 0xbb, 0xbf, ...bom],
      [0xff],
      [0xc2],
      [0xc0, 0xaf],
      [0xed, 0xa0, 0x80],
      [..._manifestBytes, 0xe2, 0x82],
    ]) {
      final result = await service.verify(
        manifestBytes: bytes,
        entryPath: 'index.dart',
        entryBytes: _entryBytes,
        signatureBytes: _golden,
        trustedKeys: TrustedPluginKeys.empty,
      );
      expect(
        (result as PluginInvalidSignature).diagnostic,
        PluginSignatureDiagnostic.invalidManifest,
      );
      await expectLater(
        service.sign(
          privateKeySeed: _seed,
          manifestBytes: bytes,
          entryPath: 'index.dart',
          entryBytes: _entryBytes,
        ),
        throwsArgumentError,
      );
    }
  });

  test('foreign domain and changed length framing cannot authenticate listed keys', () async {
    // This independent reference produces *invalid* claims, never a golden from
    // the production signer. The known-good reference remains the frozen vector.
    for (final frame in [
      _foreignFrame(domain: 'foreign.plugin.content.v1\u0000'),
      _foreignFrame(domain: 'shinga.plugin.content.v1'),
      _foreignFrame(littleEndian: true),
      _foreignFrame(includeLengths: false),
    ]) {
      final digest = (await Sha256().hash(frame)).bytes;
      final pair = await Ed25519().newKeyPairFromSeed(_seed);
      final signature = await Ed25519().sign(digest, keyPair: pair);
      final metadata = utf8.encode(
        jsonEncode({
          'signatureVersion': 1,
          'algorithm': 'Ed25519',
          'publicKey': _publicKey,
          'digest': _base64(digest),
          'signature': _base64(signature.bytes),
        }),
      );
      final result = await service.verify(
        manifestBytes: _manifestBytes,
        entryPath: 'index.dart',
        entryBytes: _entryBytes,
        signatureBytes: metadata,
        trustedKeys: TrustedPluginKeys([
          const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
        ]),
      );
      expect(result, isA<PluginInvalidSignature>());
      expect(
        (result as PluginInvalidSignature).diagnostic,
        PluginSignatureDiagnostic.digestMismatch,
      );
    }
  });

  test('metadata precedence stays ahead of paths, then digest ahead of crypto and trust', () async {
    Future<PluginSignatureVerification> check(
      List<int> manifest,
      String path,
      List<int>? signature,
    ) => service.verify(
      manifestBytes: manifest,
      entryPath: path,
      entryBytes: _entryBytes,
      signatureBytes: signature,
      trustedKeys: TrustedPluginKeys([
        const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
      ]),
    );
    expect(await check([0xff], '../bad.dart', null), isA<PluginUnsignedSignature>());
    expect(
      ((await check([0xff], '../bad.dart', [])) as PluginInvalidSignature).diagnostic,
      PluginSignatureDiagnostic.malformedSignature,
    );
    expect(
      ((await check([0xff], '../bad.dart', _golden)) as PluginInvalidSignature).diagnostic,
      PluginSignatureDiagnostic.invalidEntryPath,
    );
    final tampered = utf8.encode(
      jsonEncode({
        ...jsonDecode(utf8.decode(_golden)) as Map<String, dynamic>,
        'signature': _base64(List.filled(64, 0)),
      }),
    );
    expect(
      ((await check(utf8.encode(' $_manifest'), 'index.dart', tampered)) as PluginInvalidSignature)
          .diagnostic,
      PluginSignatureDiagnostic.digestMismatch,
    );
    expect(
      ((await check(_manifestBytes, 'index.dart', tampered)) as PluginInvalidSignature).diagnostic,
      PluginSignatureDiagnostic.signatureMismatch,
    );
  });

  test('all binary metadata fields reject length, alphabet and pad-bit aliases', () async {
    final base = jsonDecode(utf8.decode(_golden)) as Map<String, dynamic>;
    final lengths = {'publicKey': 32, 'digest': 32, 'signature': 64};
    final aliases = {
      'publicKey': '${_publicKey.substring(0, 42)}p',
      'digest': '${_digest.substring(0, 42)}t',
      'signature': '${_signature.substring(0, 85)}R',
    };
    for (final field in lengths.keys) {
      final original = base[field] as String;
      final variants = <Object?>[
        '',
        '$original=',
        '$original\n',
        ' $original',
        aliases[field],
        '+${original.substring(1)}',
        '/${original.substring(1)}',
        _base64(List.filled(lengths[field]! - 1, 0)),
        _base64(List.filled(lengths[field]! + 1, 0)),
        0,
        null,
      ];
      for (final replacement in variants) {
        final result = await service.verify(
          manifestBytes: _manifestBytes,
          entryPath: 'index.dart',
          entryBytes: _entryBytes,
          signatureBytes: utf8.encode(jsonEncode({...base, field: replacement})),
          trustedKeys: TrustedPluginKeys.empty,
        );
        expect(
          (result as PluginInvalidSignature).diagnostic,
          PluginSignatureDiagnostic.malformedSignature,
          reason: '$field: $replacement',
        );
      }
    }
  });

  test('duplicate decoded metadata names are rejected for every v1 field', () async {
    final base = jsonDecode(utf8.decode(_golden)) as Map<String, dynamic>;
    for (final field in base.keys) {
      // Use an escaped first character to alias exactly the same decoded name.
      final escaped =
          '\\u${field.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}${field.substring(1)}';
      for (final spelling in [field, escaped]) {
        final duplicate =
            '{"$spelling":${jsonEncode(base[field])},${utf8.decode(_golden).substring(1)}';
        final result = await service.verify(
          manifestBytes: _manifestBytes,
          entryPath: 'index.dart',
          entryBytes: _entryBytes,
          signatureBytes: utf8.encode(duplicate),
          trustedKeys: TrustedPluginKeys.empty,
        );
        expect(
          (result as PluginInvalidSignature).diagnostic,
          PluginSignatureDiagnostic.malformedSignature,
          reason: spelling,
        );
      }
    }
    for (final version in <Object?>[1.0, '1', null, -1, 0, 9007199254740992]) {
      final result = await service.verify(
        manifestBytes: _manifestBytes,
        entryPath: 'index.dart',
        entryBytes: _entryBytes,
        signatureBytes: utf8.encode(jsonEncode({...base, 'signatureVersion': version})),
        trustedKeys: TrustedPluginKeys.empty,
      );
      expect(
        (result as PluginInvalidSignature).diagnostic,
        PluginSignatureDiagnostic.malformedSignature,
      );
    }
  });

  test('metadata owns decoded binary values independently from parsed input aliases', () {
    final fields = jsonDecode(utf8.decode(_golden)) as Map<String, dynamic>;
    final parsed = SignatureFormatV1().parse(fields)!;
    fields.clear();
    expect(parsed.toBytes(), _golden);
    expect(parsed.keyFingerprint, _fingerprint);
    for (final bytes in [parsed.publicKey, parsed.digest, parsed.signature]) {
      expect(() => bytes[0] ^= 1, throwsUnsupportedError);
      expect(() => bytes.buffer.asUint8List()[0] ^= 1, throwsUnsupportedError);
    }
    expect(parsed.toBytes(), _golden);
  });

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
    final authenticated = result as PluginAuthenticatedSignature;
    expect(authenticated.publicKey, _publicKey);
    expect(authenticated.keyFingerprint, _fingerprint);
    expect(authenticated.digest, _digest);
  });

  test('unknown writer versions reject without fallback to the frozen v1 format', () async {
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

  test('trust is assigned only after proof by the listed key', () async {
    final official = TrustedPluginKeys([
      const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
    ]);
    final publisher = TrustedPluginKeys([
      const TrustedPluginKey(_publicKey, PluginPublisherTrust.trustedPublisher),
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
      ((await check(_manifestBytes, 'index.dart', utf8.encode('$_entry ')))
              as PluginInvalidSignature)
          .diagnostic,
      PluginSignatureDiagnostic.digestMismatch,
    );
    expect(
      ((await check(_manifestBytes, 'other.dart', _entryBytes)) as PluginInvalidSignature)
          .diagnostic,
      PluginSignatureDiagnostic.invalidEntryPath,
    );
    expect(
      ((await check(
                utf8.encode(_manifest.replaceFirst('index.dart', 'other.dart')),
                'other.dart',
                _entryBytes,
              ))
              as PluginInvalidSignature)
          .diagnostic,
      PluginSignatureDiagnostic.digestMismatch,
    );
    for (final path in ['../index.dart', r'C:\index.dart', 'con.dart', 'src//index.dart']) {
      expect(
        ((await check(_manifestBytes, path, _entryBytes)) as PluginInvalidSignature).diagnostic,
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
      ((await check(utf8.encode('{'), 'index.dart', _entryBytes)) as PluginInvalidSignature)
          .diagnostic,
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
        const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
      ]),
    );
    expect(result.status, PluginSignerStatus.shingaDeveloper);
    final authenticated = result as PluginAuthenticatedSignature;
    expect(authenticated.publicKey, _publicKey);
    expect(authenticated.digest, _digest);
    expect(authenticated.keyFingerprint, _fingerprint);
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
      {...base, 'publisher': 'Example Publisher'},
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
      expect(
        (result as PluginInvalidSignature).diagnostic,
        PluginSignatureDiagnostic.malformedSignature,
      );
    }
    final wrongDigest = await check(utf8.encode(jsonEncode({...base, 'digest': _publicKey})));
    expect(wrongDigest.status, PluginSignerStatus.invalid);
    expect(
      (wrongDigest as PluginInvalidSignature).diagnostic,
      PluginSignatureDiagnostic.digestMismatch,
    );
  });

  test('registry rejects duplicates and preserves caller collection snapshot', () async {
    final entries = <TrustedPluginKey>[
      const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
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
        const TrustedPluginKey(_publicKey, PluginPublisherTrust.shingaDeveloper),
        const TrustedPluginKey(_publicKey, PluginPublisherTrust.trustedPublisher),
      ]),
      throwsArgumentError,
    );
    expect(
      () => TrustedPluginKeys([
        const TrustedPluginKey('invalid', PluginPublisherTrust.trustedPublisher),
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

String _base64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _foreignFrame({
  String domain = 'shinga.plugin.content.v1\u0000',
  bool littleEndian = false,
  bool includeLengths = true,
}) {
  final frame = <int>[...utf8.encode(domain)];
  for (final file in [('manifest.json', _manifestBytes), ('index.dart', _entryBytes)]) {
    for (final segment in [utf8.encode(file.$1), file.$2]) {
      if (includeLengths) {
        final length = ByteData(8)
          ..setUint64(0, segment.length, littleEndian ? Endian.little : Endian.big);
        frame.addAll(length.buffer.asUint8List());
      }
      frame.addAll(segment);
    }
  }
  return frame;
}
