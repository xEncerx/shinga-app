/// A revision conflict prevents the patch's requested settings and secret changes.
final class PluginSettingsConflict implements Exception {
  /// Creates a conflict outcome.
  const PluginSettingsConflict();
}

/// A key that was initialized but is unavailable or permanently lost.
final class PluginKeyUnavailable implements Exception {
  /// Creates a fail-closed key outcome.
  const PluginKeyUnavailable();
}

/// A settings mutation or completed snapshot missing a required valid value.
final class PluginSettingsInvalid implements Exception {
  /// Creates an invalid-setting outcome.
  const PluginSettingsInvalid();
}
