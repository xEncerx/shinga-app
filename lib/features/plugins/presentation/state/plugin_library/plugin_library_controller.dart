import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

part 'plugin_library_controller.freezed.dart';
part 'plugin_library_state.dart';

/// Owns installation observation and the import action's busy lifetime.
final class PluginLibraryController extends Cubit<PluginLibraryState> {
  /// Observes the borrowed manager until this controller closes.
  PluginLibraryController(this._manager)
    : super(PluginLibraryState(plugins: List.unmodifiable(_manager.installed))) {
    _subscription = _manager.watchInstalled().listen(
      (plugins) {
        if (!isClosed) {
          emit(
            PluginLibraryState(plugins: List.unmodifiable(plugins), interaction: state.interaction),
          );
        }
      },
      onError: addError,
    );
  }

  final PluginManagerApi _manager;
  late final StreamSubscription<List<InstalledPlugin>> _subscription;
  PluginPackageAcquisition? _acquisition;
  int _generation = 0;
  bool _closing = false;
  Future<void>? _installing;

  void _emitImport(PluginImportState value) {
    if (!_closing && !isClosed) {
      emit(PluginLibraryState(plugins: state.plugins, interaction: value));
    }
  }

  void _reportUnexpected(Object error, StackTrace stack) {
    if (error is AppFailure) return;
    final safe = StateError('Plugin import failed (${error.runtimeType})');
    if (isClosed) {
      FlutterError.reportError(FlutterErrorDetails(exception: safe, stack: stack));
    } else {
      addError(safe, stack);
    }
  }

  void _failure(Object error, StackTrace stack, {bool password = false}) {
    _reportUnexpected(error, stack);
    final failure = error is AppFailure ? error : const PluginOperationFailed();
    _emitImport(password ? PluginImport$PasswordFailure(failure) : PluginImport$Failure(failure));
  }

  /// Acquires a package through the platform picker, releasing late results.
  Future<void> begin(Future<PluginPackageAcquisition?> Function() acquire) async {
    if (_closing || state.interaction is! PluginImport$Idle) return;
    final generation = ++_generation;
    _emitImport(const PluginImport$Acquiring());
    try {
      final acquisition = await acquire();
      if (_closing || generation != _generation) {
        acquisition?.close();
        return;
      }
      if (acquisition == null) {
        _emitImport(const PluginImport$Idle());
        return;
      }
      _acquisition = acquisition;
      if (acquisition.state == PluginPackageOpenState.passwordRequired) {
        _emitImport(const PluginImport$Password());
      } else {
        await prepare();
      }
    } on Object catch (error, stack) {
      if (generation == _generation) {
        _failure(error, stack);
      } else {
        _reportUnexpected(error, stack);
      }
    }
  }

  /// Prepares the retained package; a password is transient and never emitted.
  Future<void> prepare({String? password}) async {
    final acquisition = _acquisition;
    final phase = state.interaction;
    final allowed =
        phase is PluginImport$Acquiring ||
        phase is PluginImport$Password ||
        (phase is PluginImport$PasswordFailure &&
            (phase.failure is PluginArchivePasswordRequired ||
                phase.failure is PluginArchiveDecryptionFailed));
    if (_closing || acquisition == null || !allowed) return;
    final generation = _generation;
    final passwordPrompt = acquisition.state == PluginPackageOpenState.passwordRequired;
    _emitImport(PluginImport$Preparing(passwordPrompt));
    try {
      final candidate = await acquisition.prepare(password: password);
      if (!_closing && generation == _generation) {
        _emitImport(PluginImport$Candidate(candidate));
      } else {
        candidate.discard();
      }
    } on Object catch (error, stack) {
      if (generation == _generation) {
        _failure(error, stack, password: passwordPrompt);
      } else {
        _reportUnexpected(error, stack);
      }
    }
  }

  /// Installs the exact candidate approved in the confirmation dialog.
  Future<void> install() {
    final phase = state.interaction;
    if (_closing || phase is! PluginImport$Candidate || _installing != null) return Future.value();
    final work = _install(phase.candidate);
    _installing = work;
    return work.whenComplete(() => _installing = null);
  }

  Future<void> _install(PluginInstallDecision candidate) async {
    _emitImport(const PluginImport$Installing());
    try {
      final installed = await _manager.install(
        candidate,
        grantedHosts: candidate.manifest.permissions.network?.hosts ?? [],
        acknowledgedWarnings: candidate.warnings.toSet(),
        cleanReplacement: candidate.kind == PluginInstallKind.cleanReplacement,
      );
      _emitImport(PluginImport$Installed(installed));
    } on Object catch (error, stack) {
      _failure(error, stack);
    } finally {
      _acquisition?.close();
      _acquisition = null;
    }
  }

  /// Cancels an uncommitted interaction and releases its acquisition.
  void cancel() {
    if (_installing != null) return;
    _generation++;
    _acquisition?.close();
    _acquisition = null;
    _emitImport(const PluginImport$Idle());
  }

  @override
  Future<void> close() async {
    _closing = true;
    _generation++;
    try {
      await _subscription.cancel();
      await _installing;
    } finally {
      _acquisition?.close();
      _acquisition = null;
      await super.close();
    }
  }
}
