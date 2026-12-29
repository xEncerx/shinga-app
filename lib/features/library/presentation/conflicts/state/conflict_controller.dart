import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/library/domain/library_models.dart';

part 'conflict_state.dart';

/// Owns one review workspace. Borrows the local store for its lifetime.
final class ConflictCubit extends Cubit<ConflictState> {
  /// Starts with the list or one requested source.
  ConflictCubit(this._store, SourceKey? source) : super(_View(key: source)) {
    if (source != null) _follow(source);
  }

  final LibraryStore _store;
  StreamSubscription<Object?>? _list;
  StreamSubscription<ConflictReview?>? _detail;
  String? _locale;
  var _limit = 32;
  bool _closing = false;
  Completer<void>? _pending;
  Future<void>? _closed;

  void _failure(Object error, StackTrace stack) {
    if (_closing) return;
    if (error is! Exception) addError(error, stack);
    emit(state._copy(failed: true));
  }

  /// Replaces the prefix observation when the display locale changes.
  void localize(String locale) {
    if (_locale == locale) return;
    _locale = locale;
    _load();
  }

  void _load() {
    unawaited(_list?.cancel().catchError(_failure));
    _list = _store.watchConflicts(_locale!, limit: _limit).listen((page) {
      if (!_closing) emit(state._copy(page: page));
    }, onError: _failure);
  }

  /// Expands the current prefix without losing the selection.
  void more() {
    _limit += 32;
    _load();
  }

  /// Reopens failed observations, preserving the existing draft until refreshed.
  void retry() {
    if (state.busy) return;
    emit(state._copy(failed: false));
    _load();
    _follow(state.key);
  }

  /// Selects one group, or returns to the list on compact displays.
  void open(SourceKey? key) {
    if (state.busy || state.key == key) return;
    emit(state._copy(key: key, navigate: true, changed: false));
    _follow(key);
  }

  /// Moves the second column, retaining an explicit choice across pages.
  void compare(int index) {
    if (!state.busy && !state.failed) _follow(state.key, compared: index);
  }

  void _follow(SourceKey? key, {int compared = 1}) {
    unawaited(_detail?.cancel().catchError(_failure));
    _detail = key == null
        ? null
        : _store.watchReview(key, compared: compared).listen((review) {
            if (_closing || state.key != key) return;
            if (review == null) {
              emit(state._copy(navigate: true));
              _follow(null);
              return;
            }
            final old = state.draft;
            final reset = old != null && !review.sameDecision(old.review);
            emit(
              state._copy(
                draft: (
                  review: review,
                  selected: reset ? null : old?.selected,
                  fill: !reset && (old?.fill ?? false),
                ),
                changed: reset || state.changed,
              ),
            );
          }, onError: _failure);
  }

  /// Updates the preferred copy or fill option without publishing any edits.
  void choose({LibraryId? selected, bool? fill}) {
    final old = state.draft;
    if (state.busy || old == null || old.review.waiting) return;
    emit(
      state._copy(
        draft: (review: old.review, selected: selected ?? old.selected, fill: fill ?? old.fill),
        changed: false,
      ),
    );
  }

  Future<T?> _perform<T>(Future<T> Function() work) async {
    if (_closing || state.busy || state.failed) return null;
    final pending = _pending = Completer<void>();
    emit(state._copy(busy: true, changed: false));
    try {
      return await work();
    } on Exception catch (error, stack) {
      if (!_closing && error == WriteFailure.stale) {
        emit(state._copy(changed: true, navigate: true, key: state.key));
        _follow(state.key);
      } else {
        _failure(error, stack);
      }
      return null;
    } finally {
      _pending = null;
      pending.complete();
      if (!_closing) emit(state._copy(busy: false));
    }
  }

  /// Confirms only the rendered decision, never a later selection.
  Future<void> keep(ConflictDraft draft) async {
    final id = draft.selected;
    if (id == null || draft != state.draft) return;
    await _perform(() => _store.resolveConflict(draft.review, id, fill: draft.fill));
  }

  /// Captures the exact compatible groups for explicit confirmation.
  Future<ConflictBatch?> prepare() => _perform(_store.prepareBatch);

  /// Merges the confirmed set only, leaving changed groups for review.
  Future<void> merge(ConflictBatch batch) async {
    final skipped = await _perform(() => _store.resolveBatch(batch));
    if (!_closing && skipped != null && skipped > 0) emit(state._copy(changed: true));
  }

  @override
  Future<void> close() {
    _closing = true;
    return _closed ??= Future.wait<void>([?_list?.cancel(), ?_detail?.cancel(), ?_pending?.future])
        .then<void>((_) {})
        .whenComplete(() => super.close());
  }
}
