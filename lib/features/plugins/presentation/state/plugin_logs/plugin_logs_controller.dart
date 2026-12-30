import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_log_report.dart';

part 'plugin_logs_state.dart';

/// Projects the store's bounded snapshot only while the screen is visible.
final class PluginLogsController extends Cubit<PluginLogsState> {
  /// Creates a projection for one installation.
  PluginLogsController(this._manager, this.reference) : super(const PluginLogsSnapshot());

  final PluginManagerApi _manager;

  /// Concrete installation being observed.
  final SourceReference reference;
  // Canceled via _cancel func
  // ignore: cancel_subscriptions
  StreamSubscription<PluginLogEntry>? _subscription;
  int _generation = 0;
  bool _closing = false;
  final _cancellations = <Future<void>>{};

  void _beginCancel(StreamSubscription<PluginLogEntry> subscription) {
    final future = _cancel(subscription);
    _cancellations.add(future);
    unawaited(future.whenComplete(() => _cancellations.remove(future)));
  }

  Future<void> _cancel(StreamSubscription<PluginLogEntry> subscription) async {
    try {
      await subscription.cancel();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'plugin logs'),
      );
    }
  }

  /// Starts or stops observation as route and app visibility change.
  void setActive(bool active) {
    if (_closing || isClosed || active == (_subscription != null)) return;
    final generation = ++_generation;
    final previous = _subscription;
    _subscription = null;
    if (previous != null) _beginCancel(previous);
    if (!active || isClosed) return;
    try {
      _subscription = _manager
          .watchLogs(reference)
          .listen(
            (_) {
              if (generation == _generation && !_closing && !isClosed) refresh();
            },
            onError: (Object error, StackTrace stack) {
              if (generation == _generation && !_closing && !isClosed) {
                addError(error, stack);
                emit(state.copyWith(failed: true));
              }
            },
          );
      refresh();
    } on Object catch (error, stack) {
      addError(error, stack);
      emit(state.copyWith(failed: true));
    }
  }

  /// Replaces the projection with the store's current bounded snapshot.
  void refresh() {
    if (_closing || isClosed) return;
    try {
      emit(state.copyWith(view: _manager.readLogs(reference), failed: false));
    } on Object catch (error, stack) {
      addError(error, stack);
      emit(state.copyWith(failed: true));
    }
  }

  /// Clears the authoritative store and refreshes the projection.
  void clear() {
    try {
      _manager.clearLogs(reference);
      refresh();
    } on Object catch (error, stack) {
      addError(error, stack);
      emit(state.copyWith(failed: true));
    }
  }

  /// Updates the applied search query.
  void search(String query) => emit(state.copyWith(query: query));

  /// Toggles one severity in the multi-selection.
  void toggleLevel(String level) {
    final levels = Set<String>.of(state.levels);
    if (!levels.add(level)) levels.remove(level);
    emit(state.copyWith(levels: Set.unmodifiable(levels)));
  }

  /// Clears only the severity constraint, preserving the search query.
  void showAllLevels() => emit(state.copyWith(levels: const {}));

  /// Reverses admission order.
  void reverse() => emit(state.copyWith(newestFirst: !state.newestFirst));

  /// Captures the report immediately, before the calling surface is dismissed.
  Future<void> export(Future<bool> Function(Uint8List) save) async {
    if (_closing || state.export is PluginLogExport$Pending) return;
    emit(state.copyWith(export: const PluginLogExport$Pending()));
    try {
      final plugin = _manager.installed.where((item) => item.reference == reference).firstOrNull;
      if (plugin == null) throw const SourceStaleInstallation();
      final report = PluginLogReport(plugin, _manager.readLogs(reference));
      final bytes = await report.encode();
      if (_closing || isClosed) return;
      await save(bytes);
      if (!_closing && !isClosed) emit(state.copyWith(export: const PluginLogExport$Idle()));
    } on Object catch (error, stack) {
      if (isClosed) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack, library: 'plugin logs'),
        );
      } else {
        addError(error, stack);
      }
      if (!_closing && !isClosed) emit(state.copyWith(export: const PluginLogExport$Failure()));
    }
  }

  @override
  Future<void> close() async {
    _closing = true;
    ++_generation;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) _beginCancel(subscription);
    await Future.wait(_cancellations.toList());
    await super.close();
  }
}
