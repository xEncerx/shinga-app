/// Reads a frozen settings snapshot for one invocation.
abstract interface class SourceSettings {
  /// Reads a declared setting, or null when an optional setting is unset.
  ///
  /// [T] must be `String` for text, secret and select declarations, `bool` for
  /// boolean declarations, `num` for numeric declarations, or `List<String>`
  /// for multi-select declarations. Lists are read-only owned values.
  /// Unknown identifiers throw `SourceSettingsException('settings.unknown_id')`
  /// before type checking. Wrong or unsupported types throw
  /// `SourceSettingsException('settings.invalid_type')`, even when unset.
  Future<T?> get<T extends Object>(String id);
}
