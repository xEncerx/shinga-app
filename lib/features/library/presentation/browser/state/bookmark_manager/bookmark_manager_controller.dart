import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/domain/library_models.dart';

part 'bookmark_manager_state.dart';

/// Owns dictionary observation, optimistic ordering and manager mutations.
final class BookmarkManagerCubit extends Cubit<BookmarkManagerState> {
  /// Observes the borrowed dictionary capability.
  BookmarkManagerCubit(LibraryStore store)
    : this.using(
        directory: store.watchDirectory,
        reorderCommand: store.reorderBookmarks,
        selectCommand: store.selectBookmark,
        create: store.createBookmark,
        edit: store.editBookmark,
        removeCommand: store.deleteBookmark,
      );

  /// Binds the manager to the dictionary operations of its owning library.
  BookmarkManagerCubit.using({
    required this._directory,
    required this._reorderCommand,
    required this._selectCommand,
    required this._create,
    required this._edit,
    required this._removeCommand,
  }) : super(const BookmarkManagerState()) {
    observe();
  }

  final Stream<BookmarkDirectory> Function() _directory;
  final Future<void> Function(List<LibraryId>) _reorderCommand;
  final Future<void> Function(LibraryId) _selectCommand;
  final Future<LibraryId> Function({
    required String label,
    required int color,
    required String icon,
  })
  _create;
  final Future<void> Function(LibraryId, {({String? value})? label, int? color, String? icon})
  _edit;
  final Future<void> Function(LibraryId, {LibraryId? replacement}) _removeCommand;
  // Cancelled by observe() and close().
  // ignore: cancel_subscriptions
  StreamSubscription<BookmarkDirectory>? _subscription;
  final _cancellations = <Future<void>>{};
  Future<void>? _work;
  bool _closing = false;
  int _observation = 0;

  /// Restarts failed dictionary observation without discarding useful values.
  void observe() {
    if (_closing) return;
    final generation = ++_observation;
    final previous = _subscription;
    if (previous != null) {
      final cancellation = _cancel(previous);
      _cancellations.add(cancellation);
      unawaited(cancellation.whenComplete(() => _cancellations.remove(cancellation)));
    }
    emit(state.copyWith(observation: const BookmarkObservation$Loading()));
    _subscription = _directory().listen(
      (directory) {
        if (_closing || generation != _observation) return;
        final values = directory.bookmarks;
        final optimistic = state.optimistic;
        final matched =
            optimistic != null &&
            optimistic.length == values.length &&
            Iterable<int>.generate(values.length).every((i) => optimistic[i].id == values[i].id);
        emit(
          state.copyWith(
            observation: const BookmarkObservation$Ready(),
            directory: directory,
            optimistic: matched || optimistic == null
                ? null
                : _reconcile(optimistic.map((e) => e.id).toList(), values),
            clearOptimistic: matched,
          ),
        );
      },
      onError: (Object error, StackTrace stack) {
        if (generation != _observation || _closing) return;
        if (error is Error) addError(error, stack);
        emit(
          state.copyWith(
            observation: BookmarkObservation$Failure(
              libraryFailure(error),
            ),
          ),
        );
      },
    );
  }

  Future<void> _cancel(StreamSubscription<BookmarkDirectory> subscription) async {
    try {
      await subscription.cancel();
    } on Object catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    }
  }

  List<LibraryBookmark> _reconcile(List<String> order, List<LibraryBookmark> current) {
    final byId = {for (final item in current) item.id: item};
    return List.unmodifiable([
      for (final id in order) ?byId.remove(id),
      ...byId.values,
    ]);
  }

  Future<void> _mutate(
    Object session,
    Future<void> Function() command, {
    List<LibraryBookmark>? optimistic,
  }) {
    if (_closing || _work != null || state.mutation is BookmarkMutation$Pending) {
      return Future.value();
    }
    emit(state.copyWith(optimistic: optimistic, mutation: BookmarkMutation$Pending(session)));
    final work = _run(session, command, optimistic);
    _work = work;
    return work.whenComplete(() => _work = null);
  }

  Future<void> _run(
    Object session,
    Future<void> Function() command,
    List<LibraryBookmark>? optimistic,
  ) async {
    try {
      await command();
      if (!_closing) emit(state.copyWith(mutation: BookmarkMutation$Success(session)));
    } on Object catch (error, stack) {
      if (error is Error) addError(error, stack);
      if (_closing) return;
      final failure = libraryFailure(error);
      emit(
        state.copyWith(
          clearOptimistic: optimistic != null,
          mutation: optimistic == null
              ? BookmarkMutation$Failure(session, failure)
              : BookmarkMutation$ReorderFailure(
                  session,
                  failure,
                  List.unmodifiable(optimistic.map((e) => e.id)),
                ),
        ),
      );
    }
  }

  /// Changes the opening bookmark without selecting a different browser tab.
  Future<void> selectDefault(Object session, String id) {
    if (state.observation is! BookmarkObservation$Ready || state.directory?.selected == id) {
      return Future.value();
    }
    return _mutate(session, () => _selectCommand(LibraryId(id)));
  }

  /// Applies an optimistic full permutation.
  Future<void> reorder(List<LibraryBookmark> values) => _mutate(
    'reorder',
    () => _reorderCommand(values.map((item) => LibraryId(item.id)).toList()),
    optimistic: List.unmodifiable(values),
  );

  /// Retries a failed reorder against the current dictionary membership.
  Future<void> retryReorder() {
    final mutation = state.mutation;
    if (mutation is! BookmarkMutation$ReorderFailure) return Future.value();
    return reorder(_reconcile(mutation.order, state.items));
  }

  /// Saves a new or existing bookmark draft.
  Future<void> save(
    Object session, {
    required String? name,
    required int argb,
    required BookmarkIcon icon,
    LibraryBookmark? bookmark,
  }) => _mutate(session, () async {
    if (bookmark == null) {
      await _create(label: name!, color: argb, icon: icon.name);
    } else {
      await _edit(
        LibraryId(bookmark.id),
        label: name == bookmark.nameOverride ? null : (value: name),
        color: argb == bookmark.argb ? null : argb,
        icon: icon == bookmark.iconKey ? null : icon.name,
      );
    }
  });

  /// Records a replacement and removes a custom bookmark.
  Future<void> remove(Object session, String id, String? destination) => _mutate(
    session,
    () => _removeCommand(
      LibraryId(id),
      replacement: destination == null ? null : LibraryId(destination),
    ),
  );

  @override
  Future<void> close() async {
    _closing = true;
    _observation++;
    final subscription = _subscription;
    if (subscription != null) await _cancel(subscription);
    await Future.wait(_cancellations.toList());
    await _work;
    await super.close();
  }
}
