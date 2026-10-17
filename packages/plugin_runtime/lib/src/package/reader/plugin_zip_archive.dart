import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';
import 'package:plugin_protocol/plugin_protocol.dart';

/// Stable ZIP acquisition failures; encrypted damage can resemble bad passwords.
enum PluginZipFailure {
  /// An encrypted entry requires an explicit password submission.
  passwordRequired,

  /// Authentication, password verification or encrypted decoding failed.
  decryptionFailed,

  /// Framing, CRC or declared size is inconsistent.
  corrupt,

  /// An unsupported compression or encryption format was declared.
  unsupported,

  /// Paths, kinds or duplicates violate portable package safety.
  unsafe,

  /// Input, metadata or expansion exceeds host resource limits.
  tooLarge,
}

/// A safe acquisition error without entry content or password material.
final class PluginZipException implements Exception {
  /// Reports a stable, non-secret acquisition outcome.
  const PluginZipException(this.failure);

  /// The boundary that rejected this archive.
  final PluginZipFailure failure;
}

/// Metadata-first bounded ZIP selection; no archive entry is eagerly expanded.
final class PluginZipArchive {
  /// Captures exact compressed bytes and validates every entry before extraction.
  factory PluginZipArchive.open(List<int> bytes) {
    if (bytes.length > maxInputBytes) throw const PluginZipException(PluginZipFailure.tooLarge);
    final archive = PluginZipArchive._(Uint8List.fromList(bytes));
    try {
      archive._scan();
    } on PluginZipException {
      rethrow;
    } on Object {
      throw const PluginZipException(PluginZipFailure.corrupt);
    }
    return archive;
  }

  PluginZipArchive._(this._bytes) : _data = ByteData.sublistView(_bytes);

  /// Maximum exact acquisition bytes, including remote template snapshots.
  static const int maxInputBytes = 8 * 1024 * 1024;

  /// Maximum entries inspected, including unused files and directories.
  static const maxEntries = 2048;

  /// Maximum individual declared expansion, including discarded extras.
  static const int maxEntryBytes = 4 * 1024 * 1024;

  /// Maximum aggregate declared expansion across the entire archive.
  static const int maxExpandedBytes = 16 * 1024 * 1024;

  /// Maximum declared expansion ratio per entry.
  static const maxCompressionRatio = 200;

  final Uint8List _bytes;
  final ByteData _data;
  final Map<String, _ZipEntry> _entries = {};

  /// Safe regular-file paths in archive order; no recursive manifest discovery.
  List<String> get files => List.unmodifiable(
    _entries.values.where((entry) => !entry.directory).map((entry) => entry.header.filename),
  );

  /// Whether any metadata declares encrypted content, even discarded extras.
  bool get requiresPassword => _entries.values.any((entry) => entry.encrypted);

  int _u16(int offset) => _data.getUint16(offset, Endian.little);
  int _u32(int offset) => _data.getUint32(offset, Endian.little);
  Never _fail(PluginZipFailure reason) => throw PluginZipException(reason);

  void _scan() {
    if (_bytes.length < 22) _fail(PluginZipFailure.corrupt);
    var end = -1;
    final minimum = (_bytes.length - 65557).clamp(0, _bytes.length);
    for (var offset = _bytes.length - 22; offset >= minimum; offset--) {
      if (_u32(offset) == 0x06054b50 && offset + 22 + _u16(offset + 20) == _bytes.length) {
        end = offset;
        break;
      }
    }
    if (end < 0) _fail(PluginZipFailure.corrupt);
    if (_u16(end + 4) != 0 || _u16(end + 6) != 0 || _u16(end + 8) != _u16(end + 10)) {
      _fail(PluginZipFailure.unsupported);
    }
    final count = _u16(end + 10);
    final size = _u32(end + 12);
    final start = _u32(end + 16);
    if (count > maxEntries) _fail(PluginZipFailure.tooLarge);
    if (start + size != end) _fail(PluginZipFailure.corrupt);
    var cursor = start;
    var expanded = 0;
    final names = <String>{};
    final regions = <(int, int)>[];
    for (var index = 0; index < count; index++) {
      if (cursor + 46 > end || _u32(cursor) != ZipFileHeader.signature) {
        _fail(PluginZipFailure.corrupt);
      }
      final nameLength = _u16(cursor + 28);
      final extraLength = _u16(cursor + 30);
      final next = cursor + 46 + nameLength + extraLength + _u16(cursor + 32);
      if (next > end) _fail(PluginZipFailure.corrupt);
      final header = ZipFileHeader()
        ..read(InputMemoryStream(_bytes, offset: cursor + 4, length: next - cursor - 4));
      final directory = header.filename.endsWith('/');
      final name = directory
          ? header.filename.substring(0, header.filename.length - 1)
          : header.filename;
      if (!isPortablePluginPackagePath(name) || !names.add(name.toLowerCase())) {
        _fail(PluginZipFailure.unsafe);
      }
      final kind = (header.externalFileAttributes >> 16) & 0xf000;
      if (kind != 0 && kind != (directory ? 0x4000 : 0x8000)) _fail(PluginZipFailure.unsafe);
      if ((header.externalFileAttributes & 0x10) != 0 && !directory) _fail(PluginZipFailure.unsafe);
      if (header.diskNumberStart != 0 ||
          header.versionNeededToExtract > 63 ||
          (header.generalPurposeBitFlag & ~(0x800 | 0x8 | 0x6 | 0x1)) != 0) {
        _fail(PluginZipFailure.unsupported);
      }
      if (header.uncompressedSize > maxEntryBytes ||
          header.compressedSize > maxInputBytes ||
          header.uncompressedSize >
              (header.compressedSize == 0 ? 1 : header.compressedSize) * maxCompressionRatio) {
        _fail(PluginZipFailure.tooLarge);
      }
      expanded += header.uncompressedSize;
      if (expanded > maxExpandedBytes) _fail(PluginZipFailure.tooLarge);
      final aes = _aes(header.extraField ?? Uint8List(0));
      final encrypted = (header.generalPurposeBitFlag & 1) != 0;
      if ((aes != null) != (header.compressionMethod == 99) || (aes != null && !encrypted)) {
        _fail(PluginZipFailure.corrupt);
      }
      if (encrypted && header.compressedSize < (aes == null ? 12 : _aesSaltLength(aes) + 12)) {
        _fail(PluginZipFailure.corrupt);
      }
      final method = aes?.method ?? header.compressionMethod;
      if (method != 0 && method != 8) _fail(PluginZipFailure.unsupported);
      final local = header.localHeaderOffset;
      if (local + 30 > start || _u32(local) != ZipFile.zipSignature) {
        _fail(PluginZipFailure.corrupt);
      }
      final localNameLength = _u16(local + 26);
      final localExtraLength = _u16(local + 28);
      final body = local + 30 + localNameLength + localExtraLength;
      var finish = body + header.compressedSize;
      if (finish > start ||
          _u16(local + 6) != header.generalPurposeBitFlag ||
          _u16(local + 8) != header.compressionMethod) {
        _fail(PluginZipFailure.corrupt);
      }
      if (!_equal(
        _bytes.sublist(cursor + 46, cursor + 46 + nameLength),
        _bytes.sublist(local + 30, local + 30 + localNameLength),
      )) {
        _fail(PluginZipFailure.corrupt);
      }
      final localAes = _aes(_bytes.sublist(local + 30 + localNameLength, body));
      if (localAes != aes) _fail(PluginZipFailure.corrupt);
      if ((header.generalPurposeBitFlag & 8) == 0) {
        if (_u32(local + 14) != header.crc32 ||
            _u32(local + 18) != header.compressedSize ||
            _u32(local + 22) != header.uncompressedSize) {
          _fail(PluginZipFailure.corrupt);
        }
      } else {
        if (finish + 12 > start) _fail(PluginZipFailure.corrupt);
        final descriptor = _u32(finish) == 0x08074b50 ? finish + 4 : finish;
        if (descriptor + 12 > start ||
            _u32(descriptor) != header.crc32 ||
            _u32(descriptor + 4) != header.compressedSize ||
            _u32(descriptor + 8) != header.uncompressedSize) {
          _fail(PluginZipFailure.corrupt);
        }
        finish = descriptor + 12;
      }
      if (directory && (header.uncompressedSize != 0 || encrypted)) _fail(PluginZipFailure.unsafe);
      regions.add((local, finish));
      _entries[header.filename] = _ZipEntry(header, directory, encrypted, aes, body);
      cursor = next;
    }
    if (cursor != end) _fail(PluginZipFailure.corrupt);
    regions.sort((a, b) => a.$1.compareTo(b.$1));
    for (var i = 1; i < regions.length; i++) {
      if (regions[i].$1 < regions[i - 1].$2) _fail(PluginZipFailure.corrupt);
    }
    for (final entry in _entries.values.where((entry) => !entry.directory)) {
      final prefix = '${entry.header.filename.toLowerCase()}/';
      if (names.any((name) => name.startsWith(prefix))) _fail(PluginZipFailure.unsafe);
    }
  }

  _ZipAes? _aes(List<int> bytes) {
    _ZipAes? result;
    var cursor = 0;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    while (cursor < bytes.length) {
      if (cursor + 4 > bytes.length) _fail(PluginZipFailure.corrupt);
      final id = data.getUint16(cursor, Endian.little);
      final length = data.getUint16(cursor + 2, Endian.little);
      cursor += 4;
      if (cursor + length > bytes.length) _fail(PluginZipFailure.corrupt);
      if (id == 1) _fail(PluginZipFailure.unsupported);
      if (id == 0x9901) {
        if (result != null || length != 7) _fail(PluginZipFailure.corrupt);
        final version = data.getUint16(cursor, Endian.little);
        final strength = bytes[cursor + 4];
        if ((version != 1 && version != 2) ||
            bytes[cursor + 2] != 65 ||
            bytes[cursor + 3] != 69 ||
            strength < 1 ||
            strength > 3) {
          _fail(PluginZipFailure.unsupported);
        }
        result = (
          version: version,
          strength: strength,
          method: data.getUint16(cursor + 5, Endian.little),
        );
      }
      cursor += length;
    }
    return result;
  }

  /// Expands only one selected regular file with independent authentication/CRC.
  Future<Uint8List> read(String name, {required int maxBytes, String? password}) async {
    final entry = _entries[name];
    if (entry == null || entry.directory) _fail(PluginZipFailure.corrupt);
    if (entry.header.uncompressedSize > maxBytes) _fail(PluginZipFailure.tooLarge);
    if (entry.encrypted && password == null) _fail(PluginZipFailure.passwordRequired);
    try {
      final aes = entry.aes;
      if (aes != null) await _authenticate(entry, password!);
      // archive expects password.codeUnits rather than UTF-8. For AES only,
      // HMAC's zero padding makes an empty password equivalent to one NUL byte;
      // that avoids its empty-key shortcut without changing the derived key.
      final passwordBytes = password == null ? null : utf8.encode(password);
      final adapted = passwordBytes == null
          ? null
          : String.fromCharCodes(aes != null && passwordBytes.isEmpty ? [0] : passwordBytes);
      final file = ZipFile(
        entry.header,
      )..read(InputMemoryStream(_bytes, offset: entry.header.localHeaderOffset), password: adapted);
      final output = _BoundedZipOutput(maxBytes);
      file.decompress(output);
      final bytes = output.getBytes();
      if (bytes.length != entry.header.uncompressedSize) _fail(PluginZipFailure.corrupt);
      if ((aes == null || aes.version == 1 || entry.header.crc32 != 0) &&
          getCrc32(bytes) != entry.header.crc32) {
        _fail(entry.encrypted ? PluginZipFailure.decryptionFailed : PluginZipFailure.corrupt);
      }
      return Uint8List.fromList(bytes);
    } on PluginZipException {
      rethrow;
    } on Object {
      _fail(entry.encrypted ? PluginZipFailure.decryptionFailed : PluginZipFailure.corrupt);
    }
  }

  Future<void> _authenticate(_ZipEntry entry, String password) async {
    final aes = entry.aes!;
    final saltLength = _aesSaltLength(aes);
    final keyLength = saltLength * 2;
    final raw = Uint8List.sublistView(_bytes, entry.body, entry.body + entry.header.compressedSize);
    final derived = await Pbkdf2(
      macAlgorithm: Hmac.sha1(),
      iterations: 1000,
      bits: (2 * keyLength + 2) * 8,
    ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: raw.sublist(0, saltLength));
    final key = await derived.extractBytes();
    if (!_equal(key.sublist(2 * keyLength), raw.sublist(saltLength, saltLength + 2))) {
      _fail(PluginZipFailure.decryptionFailed);
    }
    final mac = await Hmac.sha1().calculateMac(
      raw.sublist(saltLength + 2, raw.length - 10),
      secretKey: SecretKey(key.sublist(keyLength, 2 * keyLength)),
    );
    if (!_equal(mac.bytes.sublist(0, 10), raw.sublist(raw.length - 10))) {
      _fail(PluginZipFailure.decryptionFailed);
    }
  }

  /// Emits fresh selected regular files with fixed order, mode, time and storage.
  static Uint8List encode(Map<String, List<int>> files) {
    final archive = Archive();
    for (final name in files.keys.toList()..sort()) {
      if (!isPortablePluginPackagePath(name)) {
        throw const PluginZipException(PluginZipFailure.unsafe);
      }
      final file = ArchiveFile.bytes(name, files[name]!)
        ..mode = 0x1a4
        ..compression = CompressionType.none;
      archive.add(file);
    }
    return ZipEncoder().encodeBytes(archive, level: 0, modified: DateTime.utc(1980));
  }
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

typedef _ZipAes = ({int version, int strength, int method});

int _aesSaltLength(_ZipAes aes) => 4 * (aes.strength + 1);

final class _ZipEntry {
  _ZipEntry(this.header, this.directory, this.encrypted, this.aes, this.body);

  final ZipFileHeader header;
  final bool directory;
  final bool encrypted;
  final _ZipAes? aes;
  final int body;
}

final class _BoundedZipOutput extends OutputMemoryStream {
  _BoundedZipOutput(this.maximum) : super(size: maximum < 32768 ? maximum : 32768);

  final int maximum;
  void _check(int count) {
    if (count < 0 || length + count > maximum) {
      throw const PluginZipException(PluginZipFailure.tooLarge);
    }
  }

  @override
  void writeByte(int value) {
    _check(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _check(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _check(stream.length);
    super.writeStream(stream);
  }

  @override
  void writeBackReference(int distance, int count) {
    _check(count);
    super.writeBackReference(distance, count);
  }
}
