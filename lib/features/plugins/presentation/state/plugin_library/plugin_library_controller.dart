import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

part 'plugin_library_controller.freezed.dart';
part 'plugin_library_state.dart';

/// Owns installation observation and the import action's busy lifetime.
final class PluginLibraryController extends Cubit<PluginLibraryState> {
  /// Observes the borrowed manager until this controller closes.
  PluginLibraryController(PluginManagerApi manager)
    : super(PluginLibraryState(plugins: List.unmodifiable(manager.installed))) {
    _subscription = manager.watchInstalled().listen(
      (plugins) {
        if (!isClosed) {
          emit(PluginLibraryState(plugins: List.unmodifiable(plugins), importing: state.importing));
        }
      },
      onError: addError,
    );
  }

  late final StreamSubscription<List<InstalledPlugin>> _subscription;
  bool _closing = false;
  Completer<void>? _pendingImport;

  /// Prevents overlapping import interactions while preserving cancellation.
  Future<T?> runImport<T>(Future<T?> Function() action) async {
    if (_closing || state.importing) return null;
    final pending = Completer<void>();
    _pendingImport = pending;
    emit(PluginLibraryState(plugins: state.plugins, importing: true));
    try {
      return await action();
    } finally {
      if (!_closing && !isClosed) emit(PluginLibraryState(plugins: state.plugins));
      _pendingImport = null;
      pending.complete();
    }
  }

  @override
  Future<void> close() async {
    _closing = true;
    try {
      await _subscription.cancel();
    } finally {
      try {
        await _pendingImport?.future;
      } finally {
        await super.close();
      }
    }
  }
}
