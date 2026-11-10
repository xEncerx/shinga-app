part of 'app_settings_controller.dart';

/// The state for application settings.
sealed class AppSettingsState extends Equatable {
  /// Creates an [AppSettingsState] instance.
  const factory AppSettingsState({
    AppSettings settings,
    bool isLoading,
    bool hasLoaded,
    AppFailure? failure,
  }) = _AppSettingsState;

  const AppSettingsState._({
    required this.settings,
    required this.isLoading,
    required this.hasLoaded,
    this.failure,
  });

  /// The current application settings.
  final AppSettings settings;

  /// Whether a settings operation is in progress.
  final bool isLoading;

  /// Whether the persisted settings stream has delivered its initial value.
  final bool hasLoaded;

  /// The failure that occurred during an operation, if any.
  final AppFailure? failure;

  /// Creates a copy of this state with the given fields replaced.
  AppSettingsState copyWith({
    AppSettings? settings,
    bool? isLoading,
    bool? hasLoaded,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return AppSettingsState(
      settings: settings ?? this.settings,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      isLoading: isLoading ?? this.isLoading,
      failure: clearFailure ? null : failure ?? this.failure,
    );
  }

  @override
  List<Object?> get props => [settings, isLoading, hasLoaded, failure];
}

final class _AppSettingsState extends AppSettingsState {
  const _AppSettingsState({
    super.settings = AppSettings.defaults,
    super.isLoading = false,
    super.hasLoaded = false,
    super.failure,
  }) : super._();
}
