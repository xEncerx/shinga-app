import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:zxing2/qrcode.dart';

/// Decode a single still QR image in an isolated worker. The caller limits the
/// compressed input; the decoder caps dimensions before allocating pixels.
String? readInvitationImage(Uint8List bytes) {
  image.Decoder.defaultMaxPixels = 12 * 1024 * 1024;
  try {
    final decoder = image.findDecoderForData(bytes);
    if (decoder == null || decoder.startDecode(bytes) == null || decoder.numFrames() != 1) {
      return null;
    }
    final frame = decoder.decodeFrame(0);
    if (frame == null) return null;
    final rgba = frame.getBytes(order: image.ChannelOrder.rgba);
    final rgb = RGBLuminanceSource(
      frame.width,
      frame.height,
      Int32List.view(rgba.buffer, rgba.offsetInBytes, frame.width * frame.height),
    );
    final bitmap = BinaryBitmap(HybridBinarizer(rgb));
    final reader = QRCodeReader();
    String text;
    try {
      text = reader.decode(bitmap).text;
    } on ReaderException {
      // An exported, upright QR may lack surrounding finder context.
      text = reader.decode(bitmap, hints: DecodeHints()..put(DecodeHintType.pureBarcode)).text;
    }
    return text.length <= 1024 ? text : null;
  } on Exception {
    return null;
  }
}
