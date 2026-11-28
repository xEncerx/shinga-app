import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_runtime/plugin_runtime.dart';

/// Immutable local image publication, separate from source metadata and remote caches.
abstract interface class LibraryAssets {
  /// Maximum encoded bytes before allocating a decoder.
  static const int maxBytes = 8 * 1024 * 1024;

  /// Maximum intrinsic width/height before raster allocation.
  static const int maxDimension = 8192;

  /// Maximum intrinsic raster area before full decode.
  static const int maxPixels = 16 * 1024 * 1024;

  /// Copies and validates an image without publishing it. The caller owns the
  /// returned preparation until it is committed or discarded.
  Future<PreparedCover> prepareCover(String path, {PluginCancellationToken? cancellation});

  /// Releases an uncommitted preparation and its protected bytes.
  Future<void> discardCover(PreparedCover preparation);

  /// Resolves a portable ready asset ID and its intrinsic dimensions on this device.
  Future<ResolvedCover> resolve(String assetId);

  /// Reclaims unbound files/snapshots after their last persistent owner disappears.
  Future<void> collect();
}

/// An owned, unpublished image. The preview cannot mutate the stored bytes.
final class PreparedCover {
  /// Creates a preparation identity with immutable preview bytes.
  PreparedCover(this.id, Uint8List bytes, this.width, this.height)
    : bytes = bytes.asUnmodifiableView();

  /// Unique identity protected by the library until commit or discard.
  final String id;

  /// Normalized encoded WebP bytes.
  final Uint8List bytes;

  /// Normalized intrinsic width.
  final int width;

  /// Normalized intrinsic height.
  final int height;
}

/// A ready local asset and its persisted intrinsic dimensions.
final class ResolvedCover {
  /// Creates a local resolution.
  const ResolvedCover(this.file, this.width, this.height);

  /// File containing the immutable encoded asset.
  final File file;

  /// Intrinsic width.
  final int width;

  /// Intrinsic height.
  final int height;
}
