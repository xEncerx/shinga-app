/// Reads a frozen settings snapshot for one invocation.
abstract interface class SourceSettings {
  /// Reads a declared setting, or null when an optional setting is unset.
  Future<T?> get<T extends Object>(String id);
}
