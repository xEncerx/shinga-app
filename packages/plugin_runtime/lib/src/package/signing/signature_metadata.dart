import 'dart:convert';

/// Decodes JSON metadata without imposing a byte-canonical JSON serialization.
/// Duplicate top-level names (including differently escaped spellings) are
/// rejected before version dispatch; the selected codec validates its fields.
Map<String, dynamic>? parseSignatureMetadata(List<int> bytes) {
  try {
    final source = utf8.decode(bytes, allowMalformed: false);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || !_hasUniqueTopLevelKeys(source)) return null;
    return decoded;
  } on FormatException {
    return null;
  }
}

// The JSON decoder above has already validated all syntax and nesting. Walk
// only top-level member boundaries, since ordinary jsonDecode overwrites
// duplicate names before exposing the decoded map.
bool _hasUniqueTopLevelKeys(String source) {
  var index = source.indexOf('{') + 1;
  final seen = <String>{};
  while (index < source.length) {
    while (_isWhitespace(source.codeUnitAt(index))) {
      index++;
    }
    if (source.codeUnitAt(index) == 0x7d) return true; // }
    final start = index++;
    while (index < source.length) {
      final unit = source.codeUnitAt(index++);
      if (unit == 0x5c) {
        index++; // Escaped character, including an escaped quote.
      } else if (unit == 0x22) {
        break;
      }
    }
    final key = jsonDecode(source.substring(start, index)) as String;
    if (!seen.add(key)) return false;
    while (_isWhitespace(source.codeUnitAt(index))) {
      index++;
    }
    index++; // :
    var depth = 0;
    var inString = false;
    while (index < source.length) {
      final unit = source.codeUnitAt(index++);
      if (inString) {
        if (unit == 0x5c) {
          index++;
        } else if (unit == 0x22) {
          inString = false;
        }
      } else if (unit == 0x22) {
        inString = true;
      } else if (unit == 0x7b || unit == 0x5b) {
        depth++;
      } else if (unit == 0x7d || unit == 0x5d) {
        if (depth == 0) return true;
        depth--;
      } else if (unit == 0x2c && depth == 0) {
        break;
      }
    }
  }
  return true; // Valid JSON was already established by jsonDecode.
}

bool _isWhitespace(int unit) => unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d;
