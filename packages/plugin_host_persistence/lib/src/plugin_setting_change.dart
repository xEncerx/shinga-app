/// A deliberate settings change, including a secret replacement without a secret read API.
sealed class PluginSettingChange {
  /// Creates a change.
  const PluginSettingChange(this.id);

  /// Declared setting identifier.
  final String id;
}

/// Stores a validated ordinary setting.
final class SetPluginSetting extends PluginSettingChange {
  /// Creates a set change.
  const SetPluginSetting(super.id, this.value);

  /// The ordinary setting value.
  final Object value;
}

/// Unsets an optional setting.
final class RemovePluginSetting extends PluginSettingChange {
  /// Creates a remove change.
  const RemovePluginSetting(super.id);
}

/// Encrypts and replaces one secret.
final class ReplacePluginSecret extends PluginSettingChange {
  /// Creates a secret replacement.
  const ReplacePluginSecret(super.id, this.value);

  /// Plaintext used only during the host-owned encryption operation.
  final String value;
}
