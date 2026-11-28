import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/domain.dart';

/// Normalizes one bounded encoded cover without retaining its source bytes.
(Uint8List, int, int) normalizeLibraryImage(Uint8List bytes) {
  bool starts(List<int> signature) {
    if (bytes.length < signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return false;
    }
    return true;
  }

  final png = starts(const [137, 80, 78, 71, 13, 10, 26, 10]);
  final jpeg = starts(const [255, 216, 255]);
  final webp =
      bytes.length >= 12 &&
      starts(const [82, 73, 70, 70]) &&
      bytes[8] == 87 &&
      bytes[9] == 69 &&
      bytes[10] == 66 &&
      bytes[11] == 80;
  if (!png && !jpeg && !webp) throw const LibraryImageFormatUnsupported();
  try {
    Uint8List? pngExif;
    if (png) {
      var offset = 8;
      while (offset + 12 <= bytes.length) {
        final length = ByteData.sublistView(bytes, offset, offset + 4).getUint32(0);
        final end = offset + 12 + length;
        if (end > bytes.length) throw const FormatException('Truncated PNG chunk');
        final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
        if (type == 'eXIf') pngExif = Uint8List.sublistView(bytes, offset + 8, offset + 8 + length);
        if (type == 'IHDR' && length == 13) {
          final header = ByteData.sublistView(bytes, offset + 8, offset + 16);
          _checkDimensions(header.getUint32(0), header.getUint32(4));
        }
        if (type == 'acTL') throw const LibraryImageAnimated(2);
        offset = end;
        if (type == 'IEND') break;
      }
    }
    final decoder = png
        ? image.PngDecoder(maxPixels: LibraryAssets.maxPixels)
        : jpeg
        ? image.JpegDecoder(maxPixels: LibraryAssets.maxPixels)
        : image.WebPDecoder();
    final info = decoder.startDecode(bytes);
    if (info == null) throw const FormatException('Invalid image header');
    _checkDimensions(info.width, info.height);
    if (info.numFrames > 1) throw LibraryImageAnimated(info.numFrames);
    if (info is image.WebPInfo && info.hasAnimation) {
      throw LibraryImageAnimated(info.numFrames);
    }
    var result = decoder.decodeFrame(0);
    if (result == null) throw const FormatException('Invalid image data');
    if (info is image.WebPInfo) {
      if (info.exif.isNotEmpty) {
        result.exif = image.ExifData.fromInputBuffer(image.InputBuffer(info.exif.codeUnits));
      }
      final icc = info.iccp;
      if (icc != null) {
        result.iccProfile = image.IccProfile('ICC_PROFILE', image.IccProfileCompression.none, icc);
      }
    }
    if (pngExif != null) result.exif = image.ExifData.fromInputBuffer(image.InputBuffer(pngExif));
    if (result.exif.imageIfd.hasOrientation && result.exif.imageIfd.orientation != 1) {
      result = image.bakeOrientation(result);
    }
    result.exif = image.ExifData();
    final profile = result.iccProfile;
    if (profile != null) {
      try {
        final data = profile.decompressed();
        final valid =
            data.length >= 128 &&
            ByteData.sublistView(data).getUint32(0) == data.length &&
            String.fromCharCodes(data.sublist(16, 20)) == 'RGB ' &&
            String.fromCharCodes(data.sublist(36, 40)) == 'acsp';
        if (!valid) result.iccProfile = null;
      } on Object {
        result.iccProfile = null;
      }
    }
    final scale = math.min(1, math.max(1024 / result.width, 1536 / result.height));
    if (scale < 1) {
      final width = math.max(1, (result.width * scale).round());
      final height = math.max(1, (result.height * scale).round());
      result = result.hasAlpha || result.hasPalette
          ? _resizeWithAlpha(result, width, height)
          : image.copyResize(
              result,
              width: width,
              height: height,
              interpolation: image.Interpolation.average,
            );
    }
    // These settings are part of the stored-cover contract, not codec defaults.
    final encoded = image.WebPEncoder(
      lossless: false,
      quality: 85,
    ).encode(result);
    return (encoded, result.width, result.height);
  } on LibraryFailure {
    rethrow;
  } on Object catch (error, stack) {
    Error.throwWithStackTrace(
      LibraryImageInvalid(error is Exception ? error : FormatException('$error')),
      stack,
    );
  }
}

// Average colors weighted by alpha, then return straight-alpha pixels for WebP.
// This writes only the target raster; transparent source colors cannot darken edges.
image.Image _resizeWithAlpha(image.Image source, int width, int height) {
  final resized = image.Image(
    width: width,
    height: height,
    numChannels: 4,
    iccp: source.iccProfile,
  );
  final pixel = source.getPixel(0, 0);
  for (var y = 0; y < height; y++) {
    final top = y * source.height ~/ height;
    final bottom = (y + 1) * source.height ~/ height;
    for (var x = 0; x < width; x++) {
      final left = x * source.width ~/ width;
      final right = (x + 1) * source.width ~/ width;
      var red = 0.0;
      var green = 0.0;
      var blue = 0.0;
      var alpha = 0.0;
      for (var sy = top; sy < bottom; sy++) {
        for (var sx = left; sx < right; sx++) {
          source.getPixel(sx, sy, pixel);
          final a = pixel.aNormalized.toDouble();
          red += pixel.rNormalized * a;
          green += pixel.gNormalized * a;
          blue += pixel.bNormalized * a;
          alpha += a;
        }
      }
      final count = (right - left) * (bottom - top);
      resized.setPixelRgba(
        x,
        y,
        alpha == 0 ? 0 : (255 * red / alpha).round(),
        alpha == 0 ? 0 : (255 * green / alpha).round(),
        alpha == 0 ? 0 : (255 * blue / alpha).round(),
        (255 * alpha / count).round(),
      );
    }
  }
  return resized;
}

void _checkDimensions(int width, int height) {
  if (width <= 0 ||
      height <= 0 ||
      width > LibraryAssets.maxDimension ||
      height > LibraryAssets.maxDimension ||
      width * height > LibraryAssets.maxPixels) {
    throw LibraryImageDimensionsInvalid(width, height);
  }
}
