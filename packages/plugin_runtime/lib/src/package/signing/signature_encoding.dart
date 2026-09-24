import 'dart:convert';

final RegExp _base64UrlCharacters = RegExp(r'^[A-Za-z0-9_-]+$');

/// Canonical unpadded base64url; decoded length must match the v1 field.
String encodeSignatureBinary(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Decodes only canonical unpadded base64url of the required byte length.
List<int>? decodeSignatureBinary(String value, int length) {
  if (!_base64UrlCharacters.hasMatch(value)) return null;
  try {
    final bytes = base64Url.decode(base64Url.normalize(value));
    return bytes.length == length && encodeSignatureBinary(bytes) == value ? bytes : null;
  } on FormatException {
    return null;
  }
}
