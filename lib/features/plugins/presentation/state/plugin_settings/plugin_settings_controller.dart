import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

part 'plugin_settings_controller.freezed.dart';
part 'plugin_settings_state.dart';

/// Owns host reads and partial CAS, leaving secret editing in private controllers.
final class PluginSettingsCubit extends Cubit<PluginSettingsState> {
  /// Reads definitions without invoking a provider.
  PluginSettingsCubit(this._manager, this.reference) : super(const PluginSettingsState()) {
    unawaited(reload());
  }

  final PluginManagerApi _manager;

  /// Concrete installation being configured.
  final SourceReference reference;

  /// Enables or disables this concrete installation.
  Future<void> setEnabled({required bool enabled}) async {
    if (state.isLoading) return;
    final previous = state;
    emit(PluginSettingsState(view: state.view, operation: const PluginSettings$Pending()));
    try {
      await _manager.setEnabled(reference, enabled: enabled);
      if (!isClosed) {
        emit(previous.failure == null ? PluginSettingsState(view: state.view) : previous);
      }
    } on Object catch (error, stack) {
      _lifecycleFailure(error, stack);
      if (!isClosed && previous.failure != null) emit(previous);
    }
  }

  /// Uninstalls this concrete installation.
  Future<void> uninstall() async {
    if (state.isLoading) return;
    final previous = state;
    emit(PluginSettingsState(view: state.view, operation: const PluginSettings$Pending()));
    try {
      await _manager.uninstall(reference);
      if (!isClosed) {
        emit(PluginSettingsState(view: state.view, operation: const PluginSettings$Uninstalled()));
      }
    } on Object catch (error, stack) {
      _lifecycleFailure(error, stack);
      if (!isClosed && previous.failure != null) emit(previous);
    }
  }

  /// Acknowledges migration at the revision that was shown.
  Future<bool> acknowledgeMigration(int revision) async {
    if (state.isLoading) return false;
    emit(PluginSettingsState(view: state.view, operation: const PluginSettings$Pending()));
    try {
      await _manager.acknowledgeSettingsMigration(reference, revision);
      if (!isClosed) emit(PluginSettingsState(view: state.view));
      return true;
    } on Object catch (error, stack) {
      _lifecycleFailure(error, stack);
      return false;
    }
  }

  void _lifecycleFailure(Object error, StackTrace stack) {
    if (error is! AppFailure) {
      addError(StateError('Plugin lifecycle failed (${error.runtimeType})'), stack);
    }
    if (!isClosed) {
      emit(
        PluginSettingsState(
          view: state.view,
          operation: PluginSettings$LifecycleFailure(
            error is AppFailure ? error : const PluginOperationFailed(),
          ),
        ),
      );
    }
  }

  /// Explicit reload discards stale draft only when selected by the user.
  Future<void> reload() async {
    if (state.isLoading) return;
    emit(PluginSettingsState(view: state.view, operation: const PluginSettings$Pending()));
    try {
      final view = await _manager.readSettings(reference);
      if (!isClosed) emit(PluginSettingsState(view: view));
    } on Object catch (error, stack) {
      if (error is! AppFailure) {
        addError(StateError('Plugin settings read failed (${error.runtimeType})'), stack);
      }
      if (!isClosed) {
        emit(
          PluginSettingsState(
            view: state.view,
            operation: PluginSettings$Failure(
              error is AppFailure ? error : const PluginOperationFailed(),
            ),
          ),
        );
      }
    }
  }

  /// Publishes one partial patch at the revision the user actually edited.
  Future<void> save(List<PluginSettingChange> changes) async {
    final view = state.view;
    if (state.isLoading || view == null) return;
    emit(PluginSettingsState(view: view, operation: const PluginSettings$Pending(saving: true)));
    try {
      final updated = await _manager.patchSettings(
        reference,
        expectedRevision: view.revision,
        changes: changes,
      );
      if (!isClosed) {
        emit(PluginSettingsState(view: updated, operation: const PluginSettings$Saved()));
      }
    } on Object catch (error, stack) {
      if (error is! AppFailure) {
        addError(StateError('Plugin settings save failed (${error.runtimeType})'), stack);
      }
      final problem = error is AppFailure ? error : const PluginOperationFailed();
      if (!isClosed) {
        emit(PluginSettingsState(view: view, operation: PluginSettings$Failure(problem)));
      }
    }
  }
}
