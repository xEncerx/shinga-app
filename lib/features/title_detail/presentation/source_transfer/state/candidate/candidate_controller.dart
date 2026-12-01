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
  CandidateCubit(this._catalog, this._library, this.id, this.reference)
    : super(const CandidateState$Loading()) {
    load();
  }
  final SourceCatalogApi _catalog;
  final LibraryApplication _library;

  /// Original membership UUID.
  final String id;

  /// Selected source identity.
  final SourceTitleReference reference;

  /// Logical destination identity.
  LibraryKey get key => LibraryKey(reference.source.pluginId, reference.titleId);
  StreamSubscription<LibraryEntry?>? _entry;
  StreamSubscription<Map<LibraryKey, String>>? _membership;
  int _watchGeneration = 0;
  PluginCancellationController? _cancellation;
  final Set<Future<void>> _requests = {};
  CatalogTitleDetails? _details;
  LibraryEntry? _current;
  bool _entryReady = false;
  bool _membershipReady = false;
  bool _occupied = false;
  bool _closing = false;
  int _generation = 0;

  void _failed(Object error, StackTrace stack) {
    if (_closing || isClosed) return;
    addError(error, stack);
    emit(const CandidateState$Failure());
  }

  void _publish() {
    if (_closing || isClosed || _details == null || !_entryReady || !_membershipReady) return;
    final availability = _current == null
        ? CandidateAvailability.missing
        : _current!.key == key
        ? CandidateAvailability.current
        : _occupied
        ? CandidateAvailability.occupied
        : CandidateAvailability.available;
    emit(CandidateState$Ready(_details!, availability, _current));
  }

  Future<void> _restartWatches() async {
    final generation = ++_watchGeneration;
    final oldEntry = _entry;
    final oldMembership = _membership;
    _entry = null;
    _membership = null;
    _entryReady = false;
    _membershipReady = false;
    await Future.wait([
      if (oldEntry != null) oldEntry.cancel(),
      if (oldMembership != null) oldMembership.cancel(),
    ]);
    if (_closing || generation != _watchGeneration) return;
    _entry = _library
        .watchEntry(id)
        .listen(
          (value) {
            if (_closing || generation != _watchGeneration) return;
            _current = value;
            _entryReady = true;
            _publish();
          },
          onError: (Object error, StackTrace stack) {
            if (_closing || generation != _watchGeneration) return;
            _entryReady = false;
            _failed(error, stack);
          },
        );
    _membership = _library
        .watchBookmarkRefs([key])
        .listen(
          (value) {
            if (_closing || generation != _watchGeneration) return;
            _occupied = value.containsKey(key);
            _membershipReady = true;
            _publish();
          },
          onError: (Object error, StackTrace stack) {
            if (_closing || generation != _watchGeneration) return;
            _membershipReady = false;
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
        final result = await _catalog.getTitle(reference, cancellation: token.token);
        if (_closing || generation != _generation) return;
        if (result case SourceSuccess<CatalogTitleDetails>(:final value)) {
          _details = value;
          _publish();
        } else {
          emit(const CandidateState$Failure());
        }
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
      if (_membership != null) _membership!.cancel(),
      ..._requests,
    ]);
    await super.close();
  }
}
