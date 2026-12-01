import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';

part 'network_settings_state.dart';

/// Owns network validation, persistence and independently cancellable checks.
final class NetworkSettingsCubit extends Cubit<NetworkSettingsState> {
  /// Borrows the application network settings service.
  NetworkSettingsCubit(this._settings) : super(NetworkSettingsState()) {
    unawaited(_refreshSystem());
  }

  final NetworkSettings _settings;
  final _checks = <NetworkProxyMode, NetworkCheck>{};

  void _diagnose(Object error, StackTrace stack) {
    final safe = StateError('Network operation failed (${error.runtimeType})');
    if (isClosed) {
      FlutterError.reportError(FlutterErrorDetails(exception: safe, stack: stack));
    } else {
      addError(safe, stack);
    }
  }

  Future<void> _refreshSystem() async {
    try {
      await _settings.refreshSystem();
    } on Object catch (error, stack) {
      _diagnose(error, stack);
    }
  }

  /// Invalidates results whose custom URL no longer matches the draft.
  void editCustom() {
    _checks.remove(NetworkProxyMode.custom)?.cancel();
    final checks = {...state.checks}..remove(NetworkProxyMode.custom);
    emit(
      NetworkSettingsState(
        checks: checks,
        apply: state.apply is NetworkApply$Pending ? state.apply : const NetworkApply$Idle(),
      ),
    );
  }

  /// Clears validation or save feedback after changing mode.
  void editMode() {
    if (state.apply is! NetworkApply$Pending) emit(NetworkSettingsState(checks: state.checks));
  }

  bool _valid(NetworkProxyMode mode, String url) {
    try {
      if (mode == NetworkProxyMode.custom) _settings.validateCustom(url);
      return true;
    } on FormatException {
      emit(NetworkSettingsState(checks: state.checks, apply: const NetworkApply$Invalid()));
      return false;
    }
  }

  /// Checks one mode without cancelling checks for other modes.
  Future<void> check(NetworkProxyMode mode, String url) async {
    if (state.apply is NetworkApply$Pending || !_valid(mode, url)) return;
    _checks.remove(mode)?.cancel();
    NetworkCheck? check;
    try {
      check = _settings.check(mode, url);
      _checks[mode] = check;
      emit(
        NetworkSettingsState(
          checks: {...state.checks, mode: const NetworkCheck$Pending()},
          apply: state.apply,
        ),
      );
      final result = await check.result;
      if (isClosed || !identical(_checks[mode], check)) return;
      _checks.remove(mode);
      emit(
        NetworkSettingsState(
          checks: {...state.checks, mode: NetworkCheck$Result(result)},
          apply: state.apply,
        ),
      );
    } on Object catch (error, stack) {
      _diagnose(error, stack);
      if (check != null && !identical(_checks[mode], check)) return;
      _checks.remove(mode);
      if (!isClosed) {
        final checks = {...state.checks}..remove(mode);
        emit(NetworkSettingsState(checks: checks, apply: state.apply));
      }
    }
  }

  /// Validates and applies the selected draft without publishing credentials.
  Future<void> apply(NetworkProxyMode mode, String url) async {
    if (state.apply is NetworkApply$Pending || !_valid(mode, url)) return;
    emit(NetworkSettingsState(checks: state.checks, apply: const NetworkApply$Pending()));
    try {
      await _settings.apply(mode, mode == NetworkProxyMode.custom ? url : _settings.customUrl);
      if (!isClosed) emit(NetworkSettingsState(checks: state.checks));
    } on Object catch (error, stack) {
      _diagnose(error, stack);
      if (!isClosed) {
        emit(NetworkSettingsState(checks: state.checks, apply: const NetworkApply$Failure()));
      }
    }
  }

  @override
  Future<void> close() {
    for (final check in _checks.values) {
      check.cancel();
    }
    _checks.clear();
    return super.close();
  }
}
