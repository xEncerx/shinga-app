import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  final vectors =
      (jsonDecode(File('test/fixtures/encrypted_zip/manifest.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
  for (final vector in vectors) {
    test('encrypted ZIP ${vector['file']}', () async {
      final bytes = File('test/fixtures/encrypted_zip/${vector['file']}').readAsBytesSync();
      final valid = vector['outcome'] == 'valid';
      Future<String> extract({String? password}) async {
        final archive = PluginZipArchive.open(bytes);
        expect(archive.requiresPassword, isTrue);
        return utf8.decode(
          await archive.read(archive.files.single, maxBytes: 1024, password: password),
        );
      }

      if (valid) {
        await expectLater(
          extract(),
          throwsA(
            isA<PluginZipException>().having(
              (error) => error.failure,
              'password prompt',
              PluginZipFailure.passwordRequired,
            ),
          ),
        );
        await expectLater(
          extract(password: 'incorrect-password'),
          throwsA(isA<PluginZipException>()),
        );
        expect(await extract(password: vector['password'] as String), vector['plaintext']);
      } else {
        await expectLater(
          extract(password: vector['password'] as String),
          throwsA(isA<PluginZipException>()),
        );
      }
    });
  }

  for (final strength in [null, 1, 2, 3]) {
    test(
      '${strength == null ? 'ZipCrypto' : 'AES-$strength'} framing is checked for selected and unused entries',
      () async {
        final frame = await _emptyEncryptedFrame(strength);
        final minimum = strength == null ? 12 : [20, 24, 28][strength - 1];
        expect(frame, hasLength(minimum));
        for (final unused in [false, true]) {
          for (final length in [0, minimum - 1]) {
            expect(
              () => PluginZipArchive.open(_framedZip(frame.sublist(0, length), strength, unused)),
              throwsA(_failure(PluginZipFailure.corrupt)),
            );
          }
          final archive = PluginZipArchive.open(_framedZip(frame, strength, unused));
          expect(archive.requiresPassword, isTrue);
          expect(await archive.read('empty.txt', maxBytes: 0, password: 'fixture'), isEmpty);
          if (unused) expect(await archive.read('index.dart', maxBytes: 16), utf8.encode('source'));
        }
      },
    );
  }

  test('duplicate names are rejected before selection instead of merged', () {
    final bytes = PluginZipArchive.encode({
      'a.txt': [1],
      'b.txt': [2],
    });
    _replaceAscii(bytes, 'b.txt', 'a.txt');
    expect(() => PluginZipArchive.open(bytes), throwsA(_failure(PluginZipFailure.unsafe)));
  });
  test('case aliases and file-parent collisions fail even for unused extras', () {
    for (final files in [
      {
        'a.txt': [1],
        'A.txt': [2],
      },
      {
        'folder': [1],
        'folder/file.txt': [2],
      },
    ]) {
      expect(
        () => PluginZipArchive.open(PluginZipArchive.encode(files)),
        throwsA(_failure(PluginZipFailure.unsafe)),
      );
    }
  });
  test('unsafe paths and symlink extras are rejected without target expansion', () {
    final archive = Archive()
      ..add(ArchiveFile.bytes('../outside', [1]))
      ..add(ArchiveFile.bytes('safe', [2]));
    expect(
      () => PluginZipArchive.open(ZipEncoder().encodeBytes(archive)),
      throwsA(_failure(PluginZipFailure.unsafe)),
    );
    final linked = Archive()..add(ArchiveFile.bytes('link', [1])..mode = 0xa1ff);
    expect(
      () => PluginZipArchive.open(ZipEncoder().encodeBytes(linked)),
      throwsA(_failure(PluginZipFailure.unsafe)),
    );
  });
  test('unsupported compression never falls back to stored decoding', () {
    final bytes = PluginZipArchive.encode({
      'file.txt': [1, 2],
    });
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < bytes.length - 46; i++) {
      final signature = data.getUint32(i, Endian.little);
      if (signature == 0x04034b50) data.setUint16(i + 8, 12, Endian.little);
      if (signature == 0x02014b50) data.setUint16(i + 10, 12, Endian.little);
    }
    expect(() => PluginZipArchive.open(bytes), throwsA(_failure(PluginZipFailure.unsupported)));
  });
  test('declared bombs in unused entries and actual selected limits fail closed', () async {
    final bytes = PluginZipArchive.encode({
      'unused.txt': [1],
    });
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < bytes.length - 22; i++) {
      final signature = data.getUint32(i, Endian.little);
      if (signature == 0x04034b50) {
        data.setUint32(i + 22, PluginZipArchive.maxEntryBytes + 1, Endian.little);
      }
      if (signature == 0x02014b50) {
        data.setUint32(i + 24, PluginZipArchive.maxEntryBytes + 1, Endian.little);
      }
    }
    expect(() => PluginZipArchive.open(bytes), throwsA(_failure(PluginZipFailure.tooLarge)));
    final archive = PluginZipArchive.open(
      PluginZipArchive.encode({
        'file.txt': [1, 2],
      }),
    );
    await expectLater(
      archive.read('file.txt', maxBytes: 1),
      throwsA(_failure(PluginZipFailure.tooLarge)),
    );
  });
  test('CRC is verified independently of the maintained decoder verify flag', () async {
    final bytes = PluginZipArchive.encode({
      'file.txt': [1, 2],
    });
    final data = ByteData.sublistView(bytes);
    for (var i = 0; i < bytes.length - 22; i++) {
      final signature = data.getUint32(i, Endian.little);
      if (signature == 0x04034b50) data.setUint32(i + 14, 0, Endian.little);
      if (signature == 0x02014b50) data.setUint32(i + 16, 0, Endian.little);
    }
    await expectLater(
      PluginZipArchive.open(bytes).read('file.txt', maxBytes: 16),
      throwsA(_failure(PluginZipFailure.corrupt)),
    );
  });
  test('fresh deterministic export preserves only supplied exact bytes', () async {
    final first = PluginZipArchive.encode({
      'manifest.json': [1, 2],
      'nested/entry.dart': [3, 4],
    });
    final second = PluginZipArchive.encode({
      'nested/entry.dart': [3, 4],
      'manifest.json': [1, 2],
    });
    expect(first, second);
    final archive = PluginZipArchive.open(first);
    expect(archive.files, ['manifest.json', 'nested/entry.dart']);
    expect(await archive.read('nested/entry.dart', maxBytes: 2), [3, 4]);
  });
}

Matcher _failure(PluginZipFailure failure) =>
    isA<PluginZipException>().having((error) => error.failure, 'safe outcome', failure);
void _replaceAscii(Uint8List bytes, String before, String after) {
  final needle = ascii.encode(before);
  final replacement = ascii.encode(after);
  for (var i = 0; i <= bytes.length - needle.length; i++) {
    if (List.generate(needle.length, (j) => bytes[i + j] == needle[j]).every((value) => value)) {
      bytes.setRange(i, i + needle.length, replacement);
    }
  }
}

// Independent empty encrypted frames make the exact boundary observable, without
// relying on the production encoder's compression choice or random framing.
Future<List<int>> _emptyEncryptedFrame(int? strength) async {
  if (strength != null) {
    final salt = List<int>.generate([8, 12, 16][strength - 1], (index) => index + 1);
    final keyLength = salt.length * 2;
    final key = await (await Pbkdf2(
      macAlgorithm: Hmac.sha1(),
      iterations: 1000,
      bits: (keyLength * 2 + 2) * 8,
    ).deriveKey(secretKey: SecretKey(utf8.encode('fixture')), nonce: salt)).extractBytes();
    final mac = await Hmac.sha1().calculateMac(
      [],
      secretKey: SecretKey(key.sublist(keyLength, keyLength * 2)),
    );
    return [...salt, ...key.sublist(keyLength * 2), ...mac.bytes.take(10)];
  }
  var key0 = 0x12345678;
  var key1 = 0x23456789;
  var key2 = 0x34567890;
  int crc(int value, int byte) {
    var checksum = value ^ byte;
    for (var bit = 0; bit < 8; bit++) {
      checksum = (checksum >> 1) ^ ((checksum & 1) == 0 ? 0 : 0xedb88320);
    }
    return checksum;
  }

  void update(int byte) {
    key0 = crc(key0, byte);
    key1 = ((key1 + (key0 & 255)) * 134775813 + 1) & 0xffffffff;
    key2 = crc(key2, key1 >> 24);
  }

  utf8.encode('fixture').forEach(update);
  return List<int>.generate(12, (index) {
    final temporary = key2 | 2;
    final encrypted = ((temporary * (temporary ^ 1)) >> 8) & 255;
    update(0);
    return encrypted;
  });
}

Uint8List _framedZip(List<int> frame, int? strength, bool withContent) {
  final body = BytesBuilder();
  final central = BytesBuilder();
  void word(BytesBuilder target, int value, int size) {
    final data = ByteData(size);
    if (size == 2) {
      data.setUint16(0, value, Endian.little);
    } else {
      data.setUint32(0, value, Endian.little);
    }
    target.add(data.buffer.asUint8List());
  }

  void entry(String name, List<int> bytes, bool encrypted) {
    final encoded = utf8.encode(name);
    final extra = encrypted && strength != null
        ? [0x01, 0x99, 7, 0, 2, 0, 0x41, 0x45, strength, 0, 0]
        : <int>[];
    final method = extra.isEmpty ? 0 : 99;
    final offset = body.length;
    final size = encrypted ? 0 : bytes.length;
    final crc = encrypted ? 0 : getCrc32(bytes);
    word(body, 0x04034b50, 4);
    for (final value in [20, if (encrypted) 1 else 0, method, 0, 0]) {
      word(body, value, 2);
    }
    for (final value in [crc, bytes.length, size]) {
      word(body, value, 4);
    }
    word(body, encoded.length, 2);
    word(body, extra.length, 2);
    body
      ..add(encoded)
      ..add(extra)
      ..add(bytes);
    word(central, 0x02014b50, 4);
    for (final value in [20, 20, if (encrypted) 1 else 0, method, 0, 0]) {
      word(central, value, 2);
    }
    for (final value in [crc, bytes.length, size]) {
      word(central, value, 4);
    }
    for (final value in [encoded.length, extra.length, 0, 0, 0]) {
      word(central, value, 2);
    }
    word(central, 0, 4);
    word(central, offset, 4);
    central
      ..add(encoded)
      ..add(extra);
  }

  if (withContent) {
    entry('index.dart', utf8.encode('source'), false);
  }
  entry('empty.txt', frame, true);
  final offset = body.length;
  body.add(central.toBytes());
  word(body, 0x06054b50, 4);
  for (final value in [0, 0, if (withContent) 2 else 1, if (withContent) 2 else 1]) {
    word(body, value, 2);
  }
  word(body, central.length, 4);
  word(body, offset, 4);
  word(body, 0, 2);
  return body.toBytes();
}
