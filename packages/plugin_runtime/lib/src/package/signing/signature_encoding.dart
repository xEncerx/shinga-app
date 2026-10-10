import 'dart:convert';
import 'dart:typed_data';

final RegExp _base64UrlCharacters = RegExp(r'^[A-Za-z0-9_-]+$');

/// Encodes binary signature fields at the canonical unpadded base64url edge.
String encodeSignatureBinary(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Decodes canonical unpadded base64url into a fresh buffer of [length] bytes.
///
/// The retaining signature value owns the read-only view, not this edge decoder.
Uint8List? decodeSignatureBinary(String value, int length) {
  if (value.length != (length * 8 + 5) ~/ 6 || !_base64UrlCharacters.hasMatch(value)) {
    return null;
  }
  try {
    final bytes = base64Url.decode(base64Url.normalize(value));
    return bytes.length == length && encodeSignatureBinary(bytes) == value ? bytes : null;
  } on FormatException {
    return null;
  }
}
