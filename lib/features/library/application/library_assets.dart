import 'dart:io';

import 'package:plugin_runtime/plugin_runtime.dart';

/// Immutable local image publication, separate from source metadata and remote caches.
abstract interface class LibraryAssets {
  /// Maximum encoded bytes before allocating a decoder.
  static const int maxBytes = 8 * 1024 * 1024;

  /// Maximum intrinsic width/height before raster allocation.
  static const int maxDimension = 8192;

  /// Maximum intrinsic raster area before full decode.
  static const int maxPixels = 16 * 1024 * 1024;

  /// Copies and validates a fresh asset, atomically replacing only the cover.
  Future<String> importCover(String entryId, File input, {PluginCancellationToken? cancellation});

  /// Resolves a portable ready asset ID on this device only.
  Future<File> resolve(String assetId);

  /// Reclaims unbound files/snapshots after their last persistent owner disappears.
  Future<void> collect();
}
