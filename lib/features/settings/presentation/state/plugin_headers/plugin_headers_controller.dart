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

  // The host rejects a whole set without disclosing a field. Probe only
  // rejected drafts, using the same policy for names, values and casing.
  PluginHeadersState _locate(Iterable<MapEntry<String, String>> entries) {
    final names = <String>{};
    for (final (index, entry) in entries.indexed) {
      try {
        final name = _validate([MapEntry(entry.key, '')]).keys.single;
        if (!names.add(name)) return PluginHeaders$Invalid(index, HeaderProblem.duplicate);
      } on Object catch (error) {
        if (!_isRejection(error)) rethrow;
        return PluginHeaders$Invalid(index, HeaderProblem.name);
      }
      try {
        _validate([entry]);
      } on PluginNetworkException {
        return PluginHeaders$Invalid(index, HeaderProblem.value);
      }
    }
    return PluginHeaders$Invalid(names.length - 1, HeaderProblem.budget);
  }

  // The host rejects credential and cache headers with ArgumentError,
  // and malformed or duplicate entries with PluginNetworkException.
  bool _isRejection(Object error) => error is PluginNetworkException || error is ArgumentError;

  /// Validates and saves without exposing header data in state or diagnostics.
  Future<void> save(Iterable<MapEntry<String, String>> entries) async {
    if (state is PluginHeaders$Pending) return;
    Map<String, String> headers;
    try {
      headers = _validate(entries);
    } on Object catch (error, stack) {
      if (_isRejection(error)) {
        emit(_locate(entries));
        return;
      }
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
