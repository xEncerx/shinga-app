/// Hard semantic ceilings owned by the exact Plugin API-v1 DTO contract.
abstract final class SourceApiV1Limits {
  /// Maximum UTF-8 bytes in a provider-local identifier.
  static const int maxIdBytes = 128;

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

  /// Maximum alternative names in one locale.
  static const int maxAlternativeNames = 64;

  /// Maximum author names in title details.
  static const int maxAuthors = 64;

  /// Maximum provider-specific filters in one request or schema.
  static const int maxCustomFilters = 64;

  /// Maximum options in one provider-specific filter.
  static const int maxCustomFilterOptions = 256;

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
}
