import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:shinga/core/types/types.dart';
import 'package:shinga/features/settings/domain/domain.dart';

part 'plugin_headers_state.dart';

/// Validates each entry against the complete host configuration at commit time.
final class PluginHeadersCubit extends Cubit<PluginHeadersState> {
  /// Borrows the repository, host validator and built-in configuration.
  PluginHeadersCubit(this._repository, this._validate, this._defaults)
    : super(const PluginHeaders$Idle());
  final AppSettingsRepository _repository;
  final Map<String, String> Function(Iterable<MapEntry<String, String>>) _validate;
  final Map<String, String> _defaults;

  /// An empty override removes all headers; null inherits the host defaults.
  Map<String, String> effective(Map<String, String>? overrides) => overrides ?? _defaults;

  /// Whether restoring defaults would change the effective configuration.
  bool canRestore(Map<String, String>? overrides) => !mapEquals(effective(overrides), _defaults);

  /// Clears transient field errors when changing or reopening a draft.
  void edited() {
    if (state is! PluginHeaders$Pending) emit(const PluginHeaders$Idle());
  }

  /// Deletes an entry, retaining even an empty override.
  Future<bool> delete(String name) => _commit((headers) => {...headers}..remove(name));

  /// Returns to inheritance rather than persisting a copy of the defaults.
  Future<bool> restore() => _commit((_) => null);

  /// Adds or replaces a single entry, preserving order and host normalization.
  Future<bool> save(MapEntry<String, String> entry, {String? original}) => _commit((headers) {
    final entries = [
      for (final existing in headers.entries)
        if (existing.key != original) existing else entry,
      if (original == null) entry,
    ];
    try {
      return _validate(entries);
    } on Object catch (error) {
      if (error is! PluginNetworkException && error is! ArgumentError) rethrow;
      throw _Rejected(_problem(headers, entry, original));
    }
  });

  HeaderProblem _problem(
    Map<String, String> headers,
    MapEntry<String, String> entry,
    String? original,
  ) {
    // Probe only rejected sets. The host owns syntax, reserved names and budgets.
    try {
      final name = _validate([MapEntry(entry.key, '')]).keys.single;
      if (name != original && headers.containsKey(name)) return HeaderProblem.duplicate;
    } on Object catch (error) {
      if (error is! ArgumentError && error is! PluginNetworkException) rethrow;
      return HeaderProblem.name;
    }
    try {
      _validate([entry]);
    } on PluginNetworkException {
      return HeaderProblem.value;
    }
    return HeaderProblem.budget;
  }

  Future<bool> _commit(Map<String, String>? Function(Map<String, String>) edit) async {
    if (isClosed || state is PluginHeaders$Pending) return false;
    emit(const PluginHeaders$Pending());
    HeaderProblem? rejection;
    try {
      final result = await _repository.updateSettings((current) {
        try {
          return current.copyWith(pluginHeaders: edit(effective(current.pluginHeaders)));
        } on _Rejected catch (error) {
          rejection = error.problem;
          rethrow;
        }
      });
      if (isClosed) return false;
      result.foldVoid(
        (_) => emit(
          rejection == null ? const PluginHeaders$Failure() : PluginHeaders$Invalid(rejection!),
        ),
        () => emit(const PluginHeaders$Idle()),
      );
    } on Object catch (error, stack) {
      if (isClosed) return false;
      if (error is _Rejected) {
        emit(PluginHeaders$Invalid(error.problem));
      } else {
        addError(StateError('Header save failed (${error.runtimeType})'), stack);
        emit(const PluginHeaders$Failure());
      }
    }
    return state is PluginHeaders$Idle;
  }
}

class _Rejected implements Exception {
  const _Rejected(this.problem);
  final HeaderProblem problem;
}
