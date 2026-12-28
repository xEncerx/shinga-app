import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/data/library_image_processing.dart';
import 'package:shinga/features/library/domain/domain.dart';

/// Bounded picker access and off-thread normalization of a single still image.
final class LibraryImageFiles implements LibraryAssets {
  /// Does not retain selected paths or create temporary files.
  const LibraryImageFiles();

  @override
  Future<PreparedCover> prepareCover(String path) async {
    final handle = await File(path).open();
    late final Uint8List bytes;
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
    return await Isolate.run(() => PreparedCover(normalizeLibraryImage(bytes).$1));
  }
}
