import 'dart:async';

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

  /// Serializes a lifecycle action with settings operations.
  Future<bool> runLifecycle(Future<void> Function() action) async {
    if (state.isLoading) return false;
    emit(PluginSettingsState(view: state.view, isLoading: true));
    try {
      await action();
      return true;
    } finally {
      if (!isClosed) emit(PluginSettingsState(view: state.view));
    }
  }

  /// Explicit reload discards stale draft only when selected by the user.
  Future<void> reload() async {
    if (state.isLoading) return;
    emit(PluginSettingsState(view: state.view, isLoading: true));
    try {
      final view = await _manager.readSettings(reference);
      if (!isClosed) emit(PluginSettingsState(view: view));
    } on Object catch (error, stack) {
      if (error is! AppFailure) addError(error, stack);
      if (!isClosed) {
        emit(
          PluginSettingsState(
            view: state.view,
            failure: error is AppFailure ? error : const PluginOperationFailed(),
          ),
        );
      }
    }
  }

  /// Publishes one partial patch at the revision the user actually edited.
  Future<void> save(List<PluginSettingChange> changes) async {
    final view = state.view;
    if (state.isLoading || view == null) return;
    emit(PluginSettingsState(view: view, isLoading: true));
    try {
      final updated = await _manager.patchSettings(
        reference,
        expectedRevision: view.revision,
        changes: changes,
      );
      if (!isClosed) emit(PluginSettingsState(view: updated, saved: true));
    } on Object catch (error, stack) {
      if (error is! AppFailure) addError(error, stack);
      final problem = error is AppFailure ? error : const PluginOperationFailed();
      if (!isClosed) emit(PluginSettingsState(view: view, failure: problem));
    }
  }
}
