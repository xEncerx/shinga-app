import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/plugins.dart';

part 'candidate_state.dart';

/// Owns source acquisition and live destination availability.
final class CandidateCubit extends Cubit<CandidateState> {
  /// Starts source acquisition and membership watches.
  CandidateCubit(this._library, this.origin, this.reference)
    : super(const CandidateState$Loading()) {
    load();
  }
  final LibraryApplication _library;

  /// Original membership UUID.
  final EntryTarget origin;

  /// Selected source identity.
  final SourceTitleReference reference;

  /// Logical destination identity.
  SourceKey get key => SourceKey(reference.source.pluginId, reference.titleId);
  StreamSubscription<TransferObservation>? _entry;
  int _watchGeneration = 0;
  PluginCancellationController? _cancellation;
  final Set<Future<void>> _requests = {};
  Snapshot? _details;
  TransferObservation? _current;
  bool _closing = false;
  int _generation = 0;

  void _failed(Object error, StackTrace stack) {
    if (_closing || isClosed) return;
    if (error is Error) addError(error, stack);
    emit(const CandidateState$Failure());
  }

  void _publish() {
    final current = _current;
    if (_closing || isClosed || _details == null || current == null) return;
    final availability = current.entry == null
        ? CandidateAvailability.missing
        : current.entry!.key == key
        ? CandidateAvailability.current
        : current.destination.occupied
        ? CandidateAvailability.occupied
        : CandidateAvailability.available;
    emit(CandidateState$Ready(_details!, availability, current.entry, current.bookmark));
  }

  Future<void> _restartWatches() async {
    final generation = ++_watchGeneration;
    _current = null;
    await _entry?.cancel();
    if (_closing || generation != _watchGeneration) return;
    _entry = _library.store
        .watchTransfer(origin, key)
        .listen(
          (value) {
            if (_closing || generation != _watchGeneration) return;
            _current = value;
            _publish();
          },
          onError: (Object error, StackTrace stack) {
            if (_closing || generation != _watchGeneration) return;
            _current = null;
            _failed(error, stack);
          },
        );
  }

  /// Retries source acquisition.
  void load() {
    _cancellation?.cancel();
    final token = PluginCancellationController();
    _cancellation = token;
    final generation = ++_generation;
    _details = null;
    emit(const CandidateState$Loading());
    final watches = _restartWatches().catchError((Object error, StackTrace stack) {
      if (!_closing && generation == _generation) _failed(error, stack);
    });
    _requests.add(watches);
    unawaited(watches.whenComplete(() => _requests.remove(watches)));
    final request = () async {
      try {
        final result = await _library.preview(key, cancellation: token.token);
        if (_closing || generation != _generation) return;
        _details = result;
        _publish();
      } on Object catch (error, stack) {
        if (!_closing && generation == _generation) _failed(error, stack);
      }
    }();
    _requests.add(request);
    unawaited(request.whenComplete(() => _requests.remove(request)));
  }

  @override
  Future<void> close() async {
    _closing = true;
    _cancellation?.cancel();
    _watchGeneration++;
    await Future.wait([
      if (_entry != null) _entry!.cancel(),

      ..._requests,
    ]);
    await super.close();
  }
}
