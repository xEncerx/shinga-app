import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';

part 'network_settings_state.dart';

/// Owns network validation, persistence and independently cancellable checks.
final class NetworkSettingsCubit extends Cubit<NetworkSettingsState> {
  /// Borrows the application network settings service.
  NetworkSettingsCubit(this._settings) : super(NetworkSettingsState());

  final NetworkSettings _settings;
  final _checks = <NetworkProxyMode, NetworkCheck>{};

  // Keep the submitted values only while the write is in flight. They never
  // enter an observable state, a route argument or a diagnostic message.
  NetworkProxyMode? _submittedMode;
  String? _submittedUrl;

  /// Restores an in-flight selection when an editor is reopened.
  NetworkProxyMode get initialMode => _submittedMode ?? _settings.mode;

  /// Provides the initial contents of the obscured URL editor only.
  String get initialUrl => _submittedUrl ?? _settings.customUrl;

  void _diagnose(Object error, StackTrace stack) {
    final safe = StateError('Network operation failed (${error.runtimeType})');
    if (isClosed) {
      FlutterError.reportError(FlutterErrorDetails(exception: safe, stack: stack));
    } else {
      addError(safe, stack);
    }
  }

  /// Re-read the OS policy on entry, including platforms without change notifications.
  void enterEditor() => unawaited(_refreshSystem());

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
    if (!state.checks.containsKey(NetworkProxyMode.custom) && state.apply is NetworkApply$Idle) {
      return;
    }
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
      if (isClosed || check != null && !identical(_checks[mode], check)) return;
      _diagnose(error, stack);
      _checks.remove(mode);
      emit(
        NetworkSettingsState(
          checks: {...state.checks, mode: const NetworkCheck$Result(false)},
          apply: state.apply,
        ),
      );
    }
  }

  /// Compares the selected policy, ignoring an unused custom address.
  bool differs(NetworkProxyMode mode, String url) =>
      mode != _settings.mode || mode == NetworkProxyMode.custom && url != _settings.customUrl;

  /// Validates and applies the selected draft without publishing credentials.
  Future<void> apply(NetworkProxyMode mode, String url) async {
    if (state.apply is NetworkApply$Pending || !differs(mode, url) || !_valid(mode, url)) return;
    final address = mode == NetworkProxyMode.custom ? url : _settings.customUrl;
    _submittedMode = mode;
    _submittedUrl = address;
    emit(NetworkSettingsState(checks: state.checks, apply: const NetworkApply$Pending()));
    try {
      await _settings.apply(mode, address);
      if (!isClosed) emit(NetworkSettingsState(checks: state.checks));
    } on Object catch (error, stack) {
      _diagnose(error, stack);
      if (!isClosed) {
        emit(NetworkSettingsState(checks: state.checks, apply: const NetworkApply$Failure()));
      }
    } finally {
      _submittedMode = null;
      _submittedUrl = null;
    }
  }

  /// Checks belong to the editor; admitted writes belong to the settings shell.
  void releaseEditor() {
    _cancelChecks();
    if (!isClosed) {
      emit(
        NetworkSettingsState(
          apply: state.apply is NetworkApply$Pending ? state.apply : const NetworkApply$Idle(),
        ),
      );
    }
  }

  void _cancelChecks() {
    for (final check in _checks.values) {
      check.cancel();
    }
    _checks.clear();
  }

  @override
  Future<void> close() {
    _cancelChecks();
    return super.close();
  }
}
