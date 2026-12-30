import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/core/failures/storage_failure.dart';
import 'package:shinga/core/types/types.dart';
import 'package:shinga/features/settings/domain/domain.dart';

part 'app_settings_state.dart';

enum _AdBlockerWriteKind { toggle, filters }

/// A cubit that manages application settings state.
class AppSettingsCubit extends Cubit<AppSettingsState> {
  /// Creates an [AppSettingsCubit] instance.
  AppSettingsCubit(this._appSettingsRepository) : super(const AppSettingsState()) {
    _observe();
  }

  void _observe() {
    _settingsSubscription = _appSettingsRepository.watchSettings().listen(
      (settings) {
        if (!_closing) {
          emit(state.copyWith(settings: settings, hasLoaded: true, clearFailure: true));
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!_closing) {
          addError(StateError('Settings observation failed (${error.runtimeType})'), stack);
          emit(state.copyWith(failure: const StorageReadFailure()));
        }
      },
    );
  }

  /// The repository used to access application settings.
  final AppSettingsRepository _appSettingsRepository;
  late StreamSubscription<AppSettings> _settingsSubscription;
  bool _closing = false;
  Future<void> _writes = Future<void>.value();
  int _pendingWrites = 0;

  /// Reopens the persisted stream after a failed initial observation.
  Future<void> retryLoading() async {
    if (_closing || state.hasLoaded || state.failure == null) return;
    emit(state.copyWith(clearFailure: true));
    try {
      await _settingsSubscription.cancel();
      if (!_closing) _observe();
    } on Exception catch (error, stack) {
      addError(StateError('Settings retry failed (${error.runtimeType})'), stack);
      if (!_closing) emit(state.copyWith(failure: const StorageReadFailure()));
    }
  }

  /// Changes the reading mode setting.
  Future<void> changeReadMode(TitleReadMode readMode) =>
      _updateSettings((current) => current.copyWith(readMode: readMode));

  /// Changes the title button style setting.
  Future<void> changeTitleButtonStyle(TitleButtonStyle titleButtonStyle) =>
      _updateSettings((current) => current.copyWith(titleButtonStyle: titleButtonStyle));

  /// Changes the theme mode setting.
  Future<void> changeThemeMode(AppThemeMode themeMode) =>
      _updateSettings((current) => current.copyWith(themeMode: themeMode));

  /// Changes the color scheme setting.
  Future<void> changeColorScheme(AppColorScheme colorScheme) =>
      _updateSettings((current) => current.copyWith(colorScheme: colorScheme));

  /// Changes the language setting.
  Future<void> changeLanguage(AppLanguage language) =>
      _updateSettings((current) => current.copyWith(language: language));

  /// Changes the ad blocker status setting.
  Future<void> changeAdBlockerStatus(bool isEnabled) {
    if (_closing || state.toggleWrite is AdBlockerWrite$Pending) return Future.value();
    emit(state.copyWith(toggleWrite: const AdBlockerWrite$Pending()));
    return _updateSettings(
      (current) => current.copyWith(isAdBlockerEnabled: isEnabled),
      kind: _AdBlockerWriteKind.toggle,
    );
  }

  /// Changes the ad blocker filter subscriptions setting.
  Future<void> changeAdBlockerFilterSubscriptions(List<AdBlockerFilterSubscription> subscriptions) {
    if (_closing || state.filtersWrite is AdBlockerWrite$Pending) return Future.value();
    final draft = List<AdBlockerFilterSubscription>.unmodifiable(subscriptions);
    emit(state.copyWith(filtersWrite: const AdBlockerWrite$Pending()));
    return _updateSettings(
      (current) => current.copyWith(adBlockerFilterSubscriptions: draft),
      kind: _AdBlockerWriteKind.filters,
    );
  }

  Future<void> _updateSettings(
    AppSettings Function(AppSettings) update, {
    _AdBlockerWriteKind? kind,
  }) {
    if (_closing) return Future<void>.value();
    _pendingWrites++;
    emit(state.copyWith(isLoading: true, clearFailure: true));
    final operation = _writes.then((_) async {
      try {
        final result = await _appSettingsRepository.updateSettings(update);
        result.foldVoid(
          (failure) {
            if (!_closing && kind == _AdBlockerWriteKind.toggle) {
              emit(state.copyWith(toggleWrite: AdBlockerWrite$Failure(failure)));
            }
            if (!_closing && kind == _AdBlockerWriteKind.filters) {
              emit(state.copyWith(filtersWrite: AdBlockerWrite$Failure(failure)));
            }
            if (_closing) {
              FlutterError.reportError(
                FlutterErrorDetails(
                  exception: failure,
                  context: ErrorDescription('while saving settings during shutdown'),
                ),
              );
            } else if (kind != _AdBlockerWriteKind.filters) {
              // Filter writes report their own failure inside the active editor.
              emit(state.copyWith(failure: failure));
            }
          },
          () {
            if (!_closing) {
              emit(
                state.copyWith(
                  clearFailure: true,
                  toggleWrite: kind == _AdBlockerWriteKind.toggle
                      ? const AdBlockerWrite$Idle()
                      : null,
                  filtersWrite: kind == _AdBlockerWriteKind.filters
                      ? const AdBlockerWrite$Idle()
                      : null,
                ),
              );
            }
          },
        );
      } on Object catch (error, stack) {
        if (!_closing && kind == _AdBlockerWriteKind.toggle) {
          emit(state.copyWith(toggleWrite: const AdBlockerWrite$Failure(StorageWriteFailure())));
        }
        if (!_closing && kind == _AdBlockerWriteKind.filters) {
          emit(state.copyWith(filtersWrite: const AdBlockerWrite$Failure(StorageWriteFailure())));
        }
        if (!_closing) {
          addError(error, stack);
          if (kind != _AdBlockerWriteKind.filters) {
            emit(state.copyWith(failure: const StorageWriteFailure()));
          }
        } else {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              context: ErrorDescription('while saving settings during shutdown'),
            ),
          );
        }
      } finally {
        _pendingWrites--;
        if (!_closing && _pendingWrites == 0) {
          emit(state.copyWith(isLoading: false));
        }
      }
    });
    _writes = operation.catchError((Object _) {});
    return operation;
  }

  @override
  Future<void> close() async {
    _closing = true;
    try {
      await _settingsSubscription.cancel();
    } finally {
      await _writes;
      await super.close();
    }
  }
}
