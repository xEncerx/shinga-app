import 'package:plugin_protocol/plugin_limits.dart';

/// Hard semantic ceilings owned by the exact Plugin API-v1 DTO contract.
abstract final class SourceApiV1Limits {
  /// Maximum canonical request bytes, preserving API-v1 admission independently.
  static const int maxRequestBytes = PluginProtocolLimits.maxInvocationInputBytes;

  /// Maximum canonical result bytes, preserving API-v1 admission independently.
  static const int maxResultBytes = PluginProtocolLimits.maxInvocationOutputBytes;

  /// Maximum UTF-8 bytes in a provider-local search/section/option identifier.
  static const int maxIdBytes = 128;

  /// Maximum UTF-8 bytes in a source title identity, independent of search IDs.
  static const int maxTitleIdBytes = 1024;

  /// Maximum UTF-8 bytes in a remote URI.
  static const int maxUrlBytes = 4096;

  /// Maximum locale entries in one localized field.
  static const int maxLocales = 32;

  /// Maximum UTF-8 bytes in one localized value.
  static const int maxLocalizedValueBytes = 4096;

  /// Maximum UTF-8 bytes in one description value.
  static const int maxDescriptionBytes = 64 * 1024;

  /// Maximum previews in one search page.
  static const int maxSearchItems = 100;

  /// Maximum sections in one home result.
  static const int maxHomeSections = 32;

  /// Maximum previews in one home section.
  static const int maxHomeSectionItems = 100;

  /// Maximum alternative names in the complete ordered list.
  static const int maxAlternativeNames = 64;

  /// Maximum author names in title details.
  static const int maxAuthors = 64;

  /// Maximum ordered sections in a search schema.
  static const int maxSearchSections = 64;

  /// Maximum fields across all sections in a search schema.
  static const int maxSearchFields = 64;

  /// Maximum selected field entries in a search request.
  static const int maxSelectedValues = 64;

  /// Maximum options in one choice field.
  static const int maxChoiceOptions = 1000;

  /// Maximum combined included and excluded option IDs in one value.
  static const int maxChoiceSelections = 1000;

  /// Maximum UTF-8 bytes in query or selected text.
  static const int maxSearchTextBytes = 4096;

  /// Maximum provider-local sort definitions.
  static const int maxSearchSorts = 1000;

  /// Maximum serialized bytes in opaque continuation state.
  static const int maxContinuationBytes = 16 * 1024;
}

/// Owns exact API-v1 validation shared by DTO construction and its codec.
abstract final class SourceApiV1Validation {
  /// Whether [value] is a usable absolute HTTP(S) URI with a host.
  static bool isRemoteUri(Uri value) {
    return value.isAbsolute &&
        (value.scheme == 'http' || value.scheme == 'https') &&
        value.hasAuthority &&
        value.host.isNotEmpty;
  }

  /// Whether a finite number preserves integer precision across the wire.
  static bool isSearchNumber(num value, {bool integerOnly = false}) {
    if (!value.isFinite) return false;
    final integral = value % 1 == 0;
    return (!integerOnly || integral) &&
        (!integral ||
            value >= -PluginProtocolLimits.maxJsSafeInteger &&
                value <= PluginProtocolLimits.maxJsSafeInteger);
  }

  /// Whether optional inclusive bounds obey the declared numeric domain.
  static bool areOrderedBounds(num? min, num? max, {bool integerOnly = false}) =>
      (min == null || isSearchNumber(min, integerOnly: integerOnly)) &&
      (max == null || isSearchNumber(max, integerOnly: integerOnly)) &&
      (min == null || max == null || min <= max);

  /// Whether a selected number belongs to the declared inclusive domain.
  static bool isWithinBounds(num value, num? min, num? max, {bool integerOnly = false}) =>
      isSearchNumber(value, integerOnly: integerOnly) &&
      (min == null || value >= min) &&
      (max == null || value <= max);

  /// Whether a provider-local ID is nonblank and bounded, with no reserved IDs.
  static bool isSearchId(String value) =>
      isBoundedText(value, SourceApiV1Limits.maxIdBytes, allowEmpty: false);

  /// Whether a source title identity fits its separate nonblank UTF-8 ceiling.
  static bool isTitleId(String value) =>
      isBoundedText(value, SourceApiV1Limits.maxTitleIdBytes, allowEmpty: false);

  /// Whether text fits its UTF-8 boundary without allocating an encoding.
  static bool isBoundedText(String value, int maxBytes, {bool allowEmpty = true}) =>
      value.length <= maxBytes &&
      (allowEmpty || value.trim().isNotEmpty) &&
      utf8Bytes(value) <= maxBytes;

  static final _nonAscii = RegExp(r'[\x80-\uffff]');

  /// Counts UTF-8 bytes, including replacement encoding of unpaired surrogates.
  static int utf8Bytes(String value) {
    if (!_nonAscii.hasMatch(value)) return value.length;
    var bytes = 0;
    for (var index = 0; index < value.length; index += 1) {
      final unit = value.codeUnitAt(index);
      if (unit <= 0x7f) {
        bytes += 1;
      } else if (unit <= 0x7ff) {
        bytes += 2;
      } else if (unit >= 0xd800 && unit <= 0xdbff && index + 1 < value.length) {
        final next = value.codeUnitAt(index + 1);
        if (next >= 0xdc00 && next <= 0xdfff) {
          bytes += 4;
          index += 1;
        } else {
          bytes += 3;
        }
      } else {
        bytes += 3;
      }
    }
    return bytes;
  }
}
