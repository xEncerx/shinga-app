part of 'app_settings_controller.dart';

/// Lifecycle of one independently admitted ad-blocker preference write.
sealed class AdBlockerWrite extends Equatable {
  /// Creates a write lifecycle state.
  const AdBlockerWrite();
  @override
  List<Object?> get props => [];
}

/// No write is pending.
final class AdBlockerWrite$Idle extends AdBlockerWrite {
  /// Creates an idle write state.
  const AdBlockerWrite$Idle();
}

/// The corresponding write is queued or executing.
final class AdBlockerWrite$Pending extends AdBlockerWrite {
  /// Creates a pending write state.
  const AdBlockerWrite$Pending();
}

/// The corresponding write failed.
final class AdBlockerWrite$Failure extends AdBlockerWrite {
  /// Retains the failure of the corresponding write.
  const AdBlockerWrite$Failure(this.failure);

  /// Failure of this preference write.
  final AppFailure failure;

  @override
  List<Object?> get props => [failure];
}

/// The state for application settings.
sealed class AppSettingsState extends Equatable {
  /// Creates an [AppSettingsState] instance.
  const factory AppSettingsState({
    AppSettings settings,
    bool isLoading,
    bool hasLoaded,
    AdBlockerWrite toggleWrite,
    AdBlockerWrite filtersWrite,
    AppFailure? failure,
  }) = _AppSettingsState;

  const AppSettingsState._({
    required this.settings,
    required this.isLoading,
    required this.hasLoaded,
    required this.toggleWrite,
    required this.filtersWrite,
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

  /// Status of the enablement write.
  final AdBlockerWrite toggleWrite;

  /// Status of the filter subscription write.
  final AdBlockerWrite filtersWrite;

  /// Creates a copy of this state with the given fields replaced.
  AppSettingsState copyWith({
    AppSettings? settings,
    bool? isLoading,
    bool? hasLoaded,
    AppFailure? failure,
    bool clearFailure = false,
    AdBlockerWrite? toggleWrite,
    AdBlockerWrite? filtersWrite,
  }) {
    return AppSettingsState(
      settings: settings ?? this.settings,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      isLoading: isLoading ?? this.isLoading,
      failure: clearFailure ? null : failure ?? this.failure,
      toggleWrite: toggleWrite ?? this.toggleWrite,
      filtersWrite: filtersWrite ?? this.filtersWrite,
    );
  }

  @override
  List<Object?> get props => [settings, isLoading, hasLoaded, failure, toggleWrite, filtersWrite];

  @override
  String toString() =>
      'AppSettingsState(isLoading: $isLoading, hasLoaded: $hasLoaded, failure: $failure)';
}

final class _AppSettingsState extends AppSettingsState {
  const _AppSettingsState({
    super.settings = AppSettings.defaults,
    super.isLoading = false,
    super.hasLoaded = false,
    super.failure,
    super.toggleWrite = const AdBlockerWrite$Idle(),
    super.filtersWrite = const AdBlockerWrite$Idle(),
  }) : super._();
}
