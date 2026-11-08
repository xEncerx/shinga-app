import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/domain/failures/app_failure.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Printable form state contains masked views only, never secret drafts.
final class PluginSettingsState {
  /// Represents current host view and action status.
  const PluginSettingsState({this.view, this.isLoading = false, this.failure, this.saved = false});

  /// Current immutable definitions, ordinary values and secret presence.
  final PluginSettingsView? view;

  /// Blocks competing form submissions.
  final bool isLoading;

  /// Safe recovery category.
  final AppFailure? failure;

  /// Indicates one successful explicit save.
  final bool saved;
}

/// Owns host reads and partial CAS, leaving secret editing in private controllers.
final class PluginSettingsCubit extends Cubit<PluginSettingsState> {
  /// Reads definitions without invoking a provider.
  PluginSettingsCubit(this._manager, this.reference) : super(const PluginSettingsState()) {
    unawaited(reload());
  }

  final PluginManager _manager;

  /// Concrete installation being configured.
  final SourceReference reference;

  /// Explicit reload discards stale draft only when selected by the user.
  Future<void> reload() async {
    if (state.isLoading) return;
    emit(PluginSettingsState(view: state.view, isLoading: true));
    try {
      final view = await _manager.readSettings(reference);
      if (!isClosed) emit(PluginSettingsState(view: view));
    } on Object catch (error) {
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
    } on Object catch (error) {
      final problem = error is AppFailure ? error : const PluginOperationFailed();
      if (!isClosed) emit(PluginSettingsState(view: view, failure: problem));
    }
  }
}
