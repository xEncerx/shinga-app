import 'package:shinga_library/shinga_library.dart';

export 'package:shinga_library/shinga_library.dart' show PreparedCover;

/// Picker normalization independent of publication and object lifetime.
abstract interface class LibraryAssets {
  /// Maximum encoded bytes before allocating a decoder.
  static const int maxBytes = 8 * 1024 * 1024;

  /// Maximum input dimension before raster allocation.
  static const int maxDimension = 8192;

  /// Maximum intrinsic raster area before full decode.
  static const int maxPixels = 16 * 1024 * 1024;

  /// Returns immutable normalized bytes without publishing them.
  Future<PreparedCover> prepareCover(String path);
}
