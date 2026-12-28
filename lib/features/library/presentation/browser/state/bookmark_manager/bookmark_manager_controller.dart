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
        create: store.createBookmark,
        edit: store.editBookmark,
        removeCommand: store.deleteBookmark,
      );

  /// Binds the manager to the dictionary operations of its owning library.
  BookmarkManagerCubit.using({
    required this._directory,
    required this._reorderCommand,
    required this._create,
    required this._edit,
    required this._removeCommand,
  }) : super(const BookmarkManagerState()) {
    observe();
  }

  final Stream<BookmarkDirectory> Function() _directory;
  final Future<void> Function(List<LibraryId>) _reorderCommand;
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
  StreamSubscription<List<LibraryBookmark>>? _subscription;
  final _cancellations = <Future<void>>{};
  Future<void>? _work;
  bool _closing = false;
  int _observation = 0;

  /// Restarts failed dictionary observation without discarding useful values.
  void observe() {
    final generation = ++_observation;
    final previous = _subscription;
    if (previous != null) {
      final cancellation = _cancel(previous);
      _cancellations.add(cancellation);
      unawaited(cancellation.whenComplete(() => _cancellations.remove(cancellation)));
    }
    emit(state.copyWith(observation: const BookmarkObservation$Loading()));
    _subscription = _directory()
        .map((value) => value.bookmarks)
        .listen(
          (values) {
            if (_closing || generation != _observation) return;
            final committed = List<LibraryBookmark>.unmodifiable(values);
            final optimistic = state.optimistic;
            final matched =
                optimistic != null &&
                optimistic.length == values.length &&
                Iterable<int>.generate(values.length)
                    .every((i) => optimistic[i].id == values[i].id);
            emit(
              state.copyWith(
                observation: const BookmarkObservation$Ready(),
                committed: committed,
                optimistic: matched
                    ? null
                    : optimistic == null
                    ? null
                    : _reconcile(optimistic.map((e) => e.id).toList(), committed),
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

  Future<void> _cancel(StreamSubscription<List<LibraryBookmark>> subscription) async {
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

  Future<void> _track(Future<void> work) {
    _work = work;
    return work.whenComplete(() => _work = null);
  }

  void _failed(Object session, Object error, StackTrace stack, {List<String>? order}) {
    if (error is Error) addError(error, stack);
    if (!_closing) {
      final failure = libraryFailure(error);
      emit(
        state.copyWith(
          clearOptimistic: true,
          mutation: order == null
              ? BookmarkMutation$Failure(session, failure)
              : BookmarkMutation$ReorderFailure(session, failure, order),
        ),
      );
    }
  }

  /// Applies an optimistic full permutation.
  Future<void> reorder(List<LibraryBookmark> values) {
    if (_closing || _work != null || state.mutation is BookmarkMutation$Pending) {
      return Future.value();
    }
    return _track(_reorder(values));
  }

  Future<void> _reorder(List<LibraryBookmark> values) async {
    final order = values.map((e) => e.id).toList(growable: false);
    const session = 'reorder';
    emit(
      state.copyWith(
        optimistic: List.unmodifiable(values),
        mutation: const BookmarkMutation$Pending(session),
      ),
    );
    try {
      await _reorderCommand(order.map(LibraryId.new).toList());
      if (!_closing) emit(state.copyWith(mutation: const BookmarkMutation$Success(session)));
    } on Object catch (error, stack) {
      _failed(session, error, stack, order: order);
    }
  }

  /// Retries a failed reorder against the current dictionary membership.
  Future<void> retryReorder() {
    final mutation = state.mutation;
    if (mutation is! BookmarkMutation$ReorderFailure) return Future.value();
    return reorder(_reconcile(mutation.order, state.committed));
  }

  /// Saves a new or existing bookmark draft.
  Future<void> save(
    Object session, {
    required String? name,
    required int argb,
    required BookmarkIcon icon,

    LibraryBookmark? bookmark,
  }) {
    if (_closing || _work != null || state.mutation is BookmarkMutation$Pending) {
      return Future.value();
    }
    return _track(_save(session, bookmark, name, argb, icon));
  }

  Future<void> _save(
    Object session,
    LibraryBookmark? bookmark,
    String? name,
    int argb,
    BookmarkIcon icon,
  ) async {
    emit(state.copyWith(mutation: BookmarkMutation$Pending(session)));
    try {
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
      if (!_closing) emit(state.copyWith(mutation: BookmarkMutation$Success(session)));
    } on Object catch (error, stack) {
      _failed(session, error, stack);
    }
  }

  /// Records a replacement and removes a custom bookmark.
  Future<void> remove(Object session, String id, String? destination) {
    if (_closing || _work != null || state.mutation is BookmarkMutation$Pending) {
      return Future.value();
    }
    return _track(_remove(session, id, destination));
  }

  Future<void> _remove(Object session, String id, String? destination) async {
    emit(state.copyWith(mutation: BookmarkMutation$Pending(session)));
    try {
      await _removeCommand(
        LibraryId(id),
        replacement: destination == null ? null : LibraryId(destination),
      );
      if (!_closing) emit(state.copyWith(mutation: BookmarkMutation$Success(session)));
    } on Object catch (error, stack) {
      _failed(session, error, stack);
    }
  }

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
