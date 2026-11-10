part of 'plugin_library_controller.dart';

/// Immutable plugin list and independent import action status.
@freezed
abstract class PluginLibraryState with _$PluginLibraryState {
  /// Captures the installed descriptors and action status.
  const factory PluginLibraryState({
    /// Current installation snapshot.
    required List<InstalledPlugin> plugins,

    /// Whether an import decision is in progress.
    @Default(false) bool importing,
  }) = _PluginLibraryState;
}
