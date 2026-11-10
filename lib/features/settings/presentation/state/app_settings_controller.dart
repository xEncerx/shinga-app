import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/core/failures/storage_failure.dart';
import 'package:shinga/core/types/types.dart';
import 'package:shinga/features/settings/domain/domain.dart';

part 'app_settings_state.dart';

/// A cubit that manages application settings state.
class AppSettingsCubit extends Cubit<AppSettingsState> {
  /// Creates an [AppSettingsCubit] instance.
  AppSettingsCubit(this._appSettingsRepository) : super(const AppSettingsState()) {
    _settingsSubscription = _appSettingsRepository.watchSettings().listen(
      (settings) {
        if (!_closing) {
          emit(state.copyWith(settings: settings, hasLoaded: true, clearFailure: true));
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!_closing) {
          addError(error, stack);
          emit(state.copyWith(failure: const StorageReadFailure()));
        }
      },
    );
  }

  /// The repository used to access application settings.
  final AppSettingsRepository _appSettingsRepository;
  late final StreamSubscription<AppSettings> _settingsSubscription;
  bool _closing = false;
  Future<void> _writes = Future<void>.value();
  int _pendingWrites = 0;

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
  Future<void> changeAdBlockerStatus(bool isEnabled) =>
      _updateSettings((current) => current.copyWith(isAdBlockerEnabled: isEnabled));

  /// Changes the ad blocker filter subscriptions setting.
  Future<void> changeAdBlockerFilterSubscriptions(
    List<AdBlockerFilterSubscription> subscriptions,
  ) {
    final draft = List<AdBlockerFilterSubscription>.unmodifiable(subscriptions);
    return _updateSettings((current) => current.copyWith(adBlockerFilterSubscriptions: draft));
  }

  Future<void> _updateSettings(AppSettings Function(AppSettings) update) {
    if (_closing) return Future<void>.value();
    _pendingWrites++;
    emit(state.copyWith(isLoading: true));
    final operation = _writes.then((_) async {
      try {
        final result = await _appSettingsRepository.updateSettings(update);
        result.foldVoid(
          (failure) {
            if (_closing) {
              FlutterError.reportError(
                FlutterErrorDetails(
                  exception: failure,
                  context: ErrorDescription('while saving settings during shutdown'),
                ),
              );
            } else {
              emit(state.copyWith(failure: failure));
            }
          },
          () {
            if (!_closing) emit(state.copyWith(clearFailure: true));
          },
        );
      } on Object catch (error, stack) {
        if (!_closing) {
          addError(error, stack);
        } else {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              context: ErrorDescription('while saving settings during shutdown'),
            ),
          );
        }
        rethrow;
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
