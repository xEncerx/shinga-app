import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/data/library_image_processing.dart';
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
  Future<(PreparedLibraryImage, Uint8List)> prepare(
    String id,
    File input, {
    PluginCancellationToken? cancellation,
  }) async {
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
    final (normalized, width, height) = await Isolate.run(() => normalizeLibraryImage(bytes));
    requireLibraryNotCancelled(cancellation);
    await File('${_file(id).path}.preparing').writeAsBytes(normalized, flush: true);
    return (PreparedLibraryImage(normalized.length, width, height, 'webp'), normalized);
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
}
