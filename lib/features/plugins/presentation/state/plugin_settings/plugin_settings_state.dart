part of 'plugin_settings_controller.dart';

/// Printable form state contains masked views only, never secret drafts.
@freezed
abstract class PluginSettingsState with _$PluginSettingsState {
  /// Represents current host view and action status.
  const factory PluginSettingsState({
    /// Current immutable definitions, ordinary values and secret presence.
    PluginSettingsView? view,

    /// Blocks competing form submissions.
    @Default(false) bool isLoading,

    /// Safe recovery category.
    AppFailure? failure,

    /// Indicates one successful explicit save.
    @Default(false) bool saved,
  }) = _PluginSettingsState;
}
