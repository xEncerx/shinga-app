import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/domain.dart';

/// Validated immutable image metadata; it contains no device-local path.
final class PreparedLibraryImage {
  /// Captures content properties before any ready reference can be published.
  const PreparedLibraryImage(this.byteLength, this.width, this.height, this.format);

  /// Encoded byte length.
  final int byteLength;

  /// Intrinsic width.
  final int width;

  /// Intrinsic height.
  final int height;

  /// Supported content format.
  final String format;
}

/// Owns bytes, image validation and permanent paths, with no database knowledge.
class LibraryImageFiles {
  /// Uses a permanent app-owned directory rather than a transient image cache.
  LibraryImageFiles(this.directory);

  /// Local infrastructure path, never a portable asset identity.
  final Directory directory;
  File _file(String id) {
    if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
        .hasMatch(id)) {
      throw ArgumentError.value(id, 'assetId');
    }
    return File('${directory.path}/$id.image');
  }

  /// Makes the app-owned root available before recovery/publication.
  Future<void> initialize() async {
    await directory.create(recursive: true);
  }

  /// Copies bounded validated bytes into an unpublished preparation file.
  Future<PreparedLibraryImage> prepare(String id, File input) async {
    final handle = await input.open();
    late Uint8List bytes;
    try {
      final length = await handle.length();
      if (length > LibraryAssets.maxBytes) {
        throw LibraryImageByteLengthInvalid(length, LibraryAssets.maxBytes);
      }
      bytes = await handle.read(LibraryAssets.maxBytes + 1);
    } finally {
      await handle.close();
    }
    if (bytes.isEmpty || bytes.length > LibraryAssets.maxBytes) {
      throw LibraryImageByteLengthInvalid(bytes.length, LibraryAssets.maxBytes);
    }
    final format = _format(bytes);
    final size = await _validate(bytes);
    await File('${_file(id).path}.preparing').writeAsBytes(bytes, flush: true);
    return PreparedLibraryImage(bytes.length, size.$1, size.$2, format);
  }

  /// Renames a flushed preparation into a fresh immutable final file.
  Future<void> publish(String id) async {
    await File('${_file(id).path}.preparing').rename(_file(id).path);
  }

  /// Resolves only this device's location; the persistence owner checks readiness.
  File resolve(String id) => _file(id);

  /// Checks a ready file during recovery without touching metadata.
  bool exists(String id) => _file(id).existsSync();

  /// Removes both possible filesystem states for an abandoned preparation.
  Future<void> discard(String id) async {
    final file = _file(id);
    final temporary = File('${file.path}.preparing');
    if (temporary.existsSync()) await temporary.delete();
    if (file.existsSync()) await file.delete();
  }

  /// Deletes only app-image files whose portable IDs have no persistent owner.
  Future<void> collectUnprotected(Set<String> protectedIds) async {
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if ((name.endsWith('.image') || name.endsWith('.image.preparing')) &&
          !protectedIds.contains(name.split('.').first)) {
        await entity.delete();
      }
    }
  }

  String _format(Uint8List bytes) {
    bool prefix(List<int> signature) =>
        bytes.length >= signature.length &&
        Iterable<int>.generate(signature.length).every((i) => bytes[i] == signature[i]);
    if (prefix(const [137, 80, 78, 71, 13, 10, 26, 10])) return 'png';
    if (prefix(const [255, 216, 255])) return 'jpeg';
    if (bytes.length >= 12 &&
        prefix(const [82, 73, 70, 70]) &&
        bytes[8] == 87 &&
        bytes[9] == 69 &&
        bytes[10] == 66 &&
        bytes[11] == 80) {
      return 'webp';
    }
    throw const LibraryImageFormatUnsupported();
  }

  Future<(int, int)> _validate(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 ||
          height <= 0 ||
          width > LibraryAssets.maxDimension ||
          height > LibraryAssets.maxDimension ||
          width * height > LibraryAssets.maxPixels) {
        throw LibraryImageDimensionsInvalid(width, height);
      }
      codec = await descriptor.instantiateCodec();
      if (codec.frameCount != 1) throw LibraryImageAnimated(codec.frameCount);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      return (width, height);
    } on LibraryFailure {
      rethrow;
    } on Exception catch (error, stackTrace) {
      Error.throwWithStackTrace(LibraryImageInvalid(error), stackTrace);
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }
}
