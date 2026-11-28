import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:shinga/features/library/data/library_image_processing.dart';
import 'package:shinga/features/library/domain/domain.dart';

void main() {
  test('normalizes alpha and orientation to a metadata-free WebP', () {
    final source = image.Image(width: 40, height: 24, numChannels: 4);
    image.fill(source, color: image.ColorRgba8(200, 20, 40, 120));
    source.exif.imageIfd.orientation = 6;
    source.exif.gpsIfd.gpsLatitude = 1.5;
    final input = image.encodeJpg(source);
    final (bytes, width, height) = normalizeLibraryImage(input);
    expect((width, height), (24, 40));
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WEBP');
    final decoded = image.decodeWebP(bytes)!;
    expect((decoded.width, decoded.height), (width, height));
    expect(decoded.exif.isEmpty, isTrue);

    final png = image.encodePng(source);
    final (alphaBytes, _, _) = normalizeLibraryImage(png);
    final alpha = image.decodeWebP(alphaBytes)!;
    expect(alpha.getPixel(0, 0).a.toInt(), 120);
  });

  test('downsampling transparent edges preserves the visible red', () {
    final source = image.Image(width: 2048, height: 3072, numChannels: 4);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x += 2) {
        source.setPixelRgba(x, y, 255, 0, 0, 255);
      }
    }
    final (bytes, width, height) = normalizeLibraryImage(image.encodePng(source));
    expect((width, height), (1024, 1536));
    final decoded = image.decodeWebP(bytes)!;
    final pixel = decoded.getPixel(500, 700);
    expect(pixel.a.toInt(), inInclusiveRange(126, 129));
    expect(pixel.r.toInt(), greaterThan(220));
    expect(pixel.g.toInt(), lessThan(25));
    expect(pixel.b.toInt(), lessThan(25));
  });

  test('PNG eXIf orientation is applied before metadata is removed', () {
    final source = image.Image(width: 19, height: 11);
    final png = image.encodePng(source);
    final exif = image.ExifData()..imageIfd.orientation = 6;
    final buffer = image.OutputBuffer();
    exif.write(buffer);
    final payload = buffer.getBytes();
    final chunk = Uint8List(payload.length + 12);
    ByteData.sublistView(chunk).setUint32(0, payload.length);
    chunk
      ..setRange(4, 8, 'eXIf'.codeUnits)
      ..setRange(8, 8 + payload.length, payload);
    ByteData.sublistView(chunk)
        .setUint32(8 + payload.length, getCrc32(chunk.sublist(4, 8 + payload.length)));
    final withExif = Uint8List.fromList([...png.sublist(0, 33), ...chunk, ...png.sublist(33)]);
    final (bytes, width, height) = normalizeLibraryImage(withExif);
    expect((width, height), (11, 19));
    expect(image.decodeWebP(bytes)!.exif.isEmpty, isTrue);
  });

  test('static WebP retains RGB profile and applies its EXIF orientation', () {
    final profile = Uint8List(128);
    ByteData.sublistView(profile).setUint32(0, profile.length);
    profile
      ..setRange(16, 20, 'RGB '.codeUnits)
      ..setRange(36, 40, 'acsp'.codeUnits);
    final source = image.Image(width: 20, height: 12)
      ..iccProfile = image.IccProfile('test', image.IccProfileCompression.none, profile);
    source.exif.imageIfd.orientation = 6;
    final input = image.WebPEncoder().encode(source);
    final (bytes, width, height) = normalizeLibraryImage(input);
    expect((width, height), (12, 20));
    final decoder = image.WebPDecoder();
    final info = decoder.startDecode(bytes)!;
    expect(info.iccp, profile);
    expect(info.exif, isEmpty);
  });

  test('cover budget keeps square detail and does not enlarge tiny images', () {
    final square = image.Image(width: 1600, height: 1600);
    final (squareBytes, width, height) = normalizeLibraryImage(image.encodePng(square));
    expect((width, height), (1536, 1536));
    final decoded = image.decodeWebP(squareBytes)!;
    expect((decoded.width, decoded.height), (1536, 1536));
    final (_, tinyWidth, tinyHeight) = normalizeLibraryImage(
      image.encodePng(image.Image(width: 13, height: 7)),
    );
    expect((tinyWidth, tinyHeight), (13, 7));
  });

  test('portrait and landscape retain the cover-fill budget', () {
    for (final (width, height, expectedWidth, expectedHeight) in [
      (1600, 2400, 1024, 1536),
      (2400, 1600, 2304, 1536),
    ]) {
      final (_, actualWidth, actualHeight) = normalizeLibraryImage(
        image.encodePng(image.Image(width: width, height: height)),
      );
      expect((actualWidth, actualHeight), (expectedWidth, expectedHeight));
    }
  });

  test('animated WebP is rejected without producing a cover', () {
    final source = image.Image(width: 8, height: 8)..addFrame(image.Image(width: 8, height: 8));
    final encoded = image.WebPEncoder().encode(source);
    expect(() => normalizeLibraryImage(encoded), throwsA(isA<LibraryImageAnimated>()));
  });

  test('bounded dimensions are checked before PNG raster allocation', () {
    final bytes = Uint8List.fromList(image.encodePng(image.Image(width: 1, height: 1)));
    ByteData.sublistView(bytes).setUint32(16, 8193);
    expect(() => normalizeLibraryImage(bytes), throwsA(isA<LibraryImageDimensionsInvalid>()));
    expect(
      () => normalizeLibraryImage(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<LibraryImageFormatUnsupported>()),
    );
  });
}
