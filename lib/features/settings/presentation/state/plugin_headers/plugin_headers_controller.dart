import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:shinga/core/types/types.dart';
import 'package:shinga/features/settings/domain/repositories/app_settings_repository.dart';

part 'plugin_headers_state.dart';

/// Validates and atomically persists the current header draft.
final class PluginHeadersCubit extends Cubit<PluginHeadersState> {
  /// Borrows the repository and the host's validation boundary.
  PluginHeadersCubit(this._repository, this._validate) : super(const PluginHeaders$Idle());

  final AppSettingsRepository _repository;
  final Map<String, String> Function(Iterable<MapEntry<String, String>>) _validate;

  /// Clears feedback when the draft changes.
  void edited() {
    if (state is! PluginHeaders$Pending) emit(const PluginHeaders$Idle());
  }

  /// Validates and saves without exposing header data in state or diagnostics.
  Future<void> save(Iterable<MapEntry<String, String>> entries) async {
    if (state is PluginHeaders$Pending) return;
    Map<String, String> headers;
    try {
      headers = _validate(entries);
    } on PluginNetworkException {
      emit(const PluginHeaders$Invalid());
      return;
    } on Object catch (error, stack) {
      addError(StateError('Header validation failed (${error.runtimeType})'), stack);
      emit(const PluginHeaders$Failure());
      return;
    }
    emit(const PluginHeaders$Pending());
    try {
      final result = await _repository.updateSettings(
        (current) => current.copyWith(pluginHeaders: headers),
      );
      if (isClosed) return;
      result.foldVoid(
        (_) => emit(const PluginHeaders$Failure()),
        () => emit(const PluginHeaders$Idle()),
      );
    } on Object catch (error, stack) {
      addError(StateError('Header save failed (${error.runtimeType})'), stack);
      if (!isClosed) emit(const PluginHeaders$Failure());
    }
  }
}
