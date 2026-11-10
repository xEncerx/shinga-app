import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:stream_transform/stream_transform.dart';

part 'library_event.dart';
part 'library_state.dart';

/// Owns lazy tab intent; one restartable stream owns all actual title reads.
final class LibraryBloc extends Bloc<LibraryEvent, LibraryState> {
  /// Leaves subscription admission to [LibraryStarted].
  LibraryBloc(this._library, {String locale = 'en'}) : super(_LibraryState(locale: locale)) {
    on<LibraryStarted>(_onStarted);
    on<LibraryBookmarkSelected>(_onBookmarkSelected);
    on<LibrarySearchChanged>(
      _onSearchChanged,
      transformer: (events, mapper) => restartable<LibrarySearchChanged>()(
        events.debounce(const Duration(milliseconds: 400)),
        mapper,
      ),
    );
    on<LibrarySortChanged>(_onSortChanged);
    on<LibraryLocaleChanged>(_onLocaleChanged);
    on<LibraryNextPageRequested>(_onNextPageRequested);
    on<LibraryRetryRequested>(_onRetryRequested);
    on<_BookmarksReceived>(_onBookmarksReceived);
    on<_DataInvalidated>(_onDataInvalidated);
    on<_SubscriptionFailed>(_onSubscriptionFailed);
    on<_ReadRequested>(_onReadRequested, transformer: restartable());
  }

  final LibraryApplication _library;
  // Cancelled in _close().
  // ignore: cancel_subscriptions
  StreamSubscription<void>? _updates;
  StreamSubscription<List<LibraryBookmark>>? _bookmarks;
  bool _closing = false;
  Future<void>? _closeFuture;

  @override
  void add(LibraryEvent event) {
    // A pager callback can race disposal. Its acknowledgement is never dropped.
    if ((_closing || isClosed) && event is LibraryNextPageRequested) {
      _complete(event.done);
      return;
    }
    super.add(event);
  }

  void _onStarted(LibraryStarted event, Emitter<LibraryState> emit) {
    if (_closing || state.bookmarksStatus != LibraryBookmarksStatus.initial) return;
    emit(state.copyWith(bookmarksStatus: LibraryBookmarksStatus.loading));
    _updates = _library.watchInvalidation().listen(
      (_) => _addSubscriptionEvent(const _DataInvalidated()),
      onError: (Object error, StackTrace stackTrace) =>
          _addSubscriptionEvent(_SubscriptionFailed(error, stackTrace)),
    );
    _bookmarks = _watchBookmarks();
  }

  StreamSubscription<List<LibraryBookmark>> _watchBookmarks() => _library.bookmarks.watch().listen(
    (values) => _addSubscriptionEvent(_BookmarksReceived(values)),
    onError: (Object error, StackTrace stackTrace) =>
        _addSubscriptionEvent(_SubscriptionFailed(error, stackTrace, bookmarks: true)),
  );

  void _addSubscriptionEvent(LibraryEvent event) {
    if (!_closing && !isClosed) add(event);
  }

  void _onBookmarksReceived(_BookmarksReceived event, Emitter<LibraryState> emit) {
    if (_closing || state.bookmarksStatus == LibraryBookmarksStatus.recovering) return;
    final previous = state.activeId;
    final ids = event.values.map((bookmark) => bookmark.id).toSet();
    final oldIndex = state.bookmarks.indexWhere((bookmark) => bookmark.id == previous);
    final active = ids.contains(previous)
        ? previous
        : event.values.isEmpty
        ? null
        : event.values[oldIndex.clamp(0, event.values.length - 1)].id;
    final next = state.copyWith(
      bookmarks: event.values,
      bookmarksStatus: LibraryBookmarksStatus.ready,
      activeId: active,
      clearActive: active == null,
      tabs: state.tabs.keys.every(ids.contains)
          ? state.tabs
          : Map.unmodifiable({
              for (final entry in state.tabs.entries)
                if (ids.contains(entry.key)) entry.key: entry.value,
            }),
    );
    if (active != previous && active != null) {
      _activate(next, active, emit);
    } else {
      emit(next);
      if (active != previous) add(const _ReadRequested(null));
    }
  }

  void _onBookmarkSelected(LibraryBookmarkSelected event, Emitter<LibraryState> emit) {
    if (_closing ||
        event.bookmarkId == state.activeId ||
        !state.bookmarks.any((bookmark) => bookmark.id == event.bookmarkId)) {
      return;
    }
    final previous = state.activeId;
    final tab = state.tabs[previous];
    final tabs = previous != null && tab is LibraryTabLoading
        ? Map<String, LibraryTabState>.unmodifiable({
            ...state.tabs,
            previous: tab.data == null ? const LibraryTabInitial() : LibraryTabReady(tab.data!),
          })
        : state.tabs;
    _activate(state.copyWith(activeId: event.bookmarkId, tabs: tabs), event.bookmarkId, emit);
  }

  void _activate(LibraryState intent, String id, Emitter<LibraryState> emit) {
    final tab = intent.tabs[id];
    final query = intent.queryFor(id);
    if (tab != null &&
        tab.isCurrent(query, intent.dataRevision) &&
        (tab is LibraryTabReady || tab is LibraryTabFailure)) {
      emit(intent);
      // Even a cached selection must cancel the previous read emitter.
      add(const _ReadRequested(null));
      return;
    }
    final limit = tab?.data?.request.query == query ? tab!.loadedLimit : 40;
    _beginRead(intent, id, limit == 0 ? 40 : limit, emit);
  }

  void _onSearchChanged(LibrarySearchChanged event, Emitter<LibraryState> emit) {
    if (_closing) return;
    final text = normalizeLibraryText(event.text);
    if (text == state.text) return;
    final intent = state.copyWith(text: text);
    final id = intent.activeId;
    if (id == null) {
      emit(intent);
    } else {
      _beginRead(intent, id, 40, emit);
    }
  }

  void _onSortChanged(LibrarySortChanged event, Emitter<LibraryState> emit) {
    if (_closing || event.sort == state.sort) return;
    final intent = state.copyWith(sort: event.sort);
    final id = intent.activeId;
    if (id == null) {
      emit(intent);
    } else {
      _beginRead(intent, id, 40, emit);
    }
  }

  void _onLocaleChanged(LibraryLocaleChanged event, Emitter<LibraryState> emit) {
    if (_closing || event.locale == state.locale) return;
    final intent = state.copyWith(locale: event.locale);
    final id = intent.activeId;
    if (id == null) {
      emit(intent);
    } else {
      _beginRead(intent, id, 40, emit);
    }
  }

  void _onDataInvalidated(_DataInvalidated event, Emitter<LibraryState> emit) {
    if (_closing) return;
    final intent = state.copyWith(dataRevision: state.dataRevision + 1);
    final id = intent.activeId;
    if (id == null) {
      emit(intent);
      return;
    }
    final loaded = intent.tabs[id]?.data;
    final limit = loaded?.request.query == intent.queryFor(id) ? loaded!.request.limit : 40;
    _beginRead(intent, id, limit, emit);
  }

  Future<void> _onRetryRequested(LibraryRetryRequested event, Emitter<LibraryState> emit) async {
    if (_closing ||
        state.bookmarksStatus == LibraryBookmarksStatus.loading ||
        state.bookmarksStatus == LibraryBookmarksStatus.recovering) {
      return;
    }
    if (state.bookmarksStatus == LibraryBookmarksStatus.failure) {
      // Claim recovery before cancellation suspends; overlapping Retry events
      // must neither replace this watch nor fall through to a title retry.
      emit(state.copyWith(bookmarksStatus: LibraryBookmarksStatus.recovering));
      try {
        await _bookmarks?.cancel();
      } on Object catch (error, stackTrace) {
        final failure = _failure(error, stackTrace);
        if (!_closing && !emit.isDone) {
          emit(
            state.copyWith(
              bookmarksStatus: LibraryBookmarksStatus.failure,
              error: failure,
              errorSequence: state.errorSequence + 1,
            ),
          );
        }
        return;
      }
      if (_closing || emit.isDone) return;
      emit(state.copyWith(bookmarksStatus: LibraryBookmarksStatus.loading));
      _bookmarks = _watchBookmarks();
      return;
    }
    final id = state.activeId;
    if (id == null) return;
    final tab = state.tabs[id];
    final limit = tab?.isCurrent(state.queryFor(id), state.dataRevision) == true
        ? tab!.requestedLimit
        : 40;
    _beginRead(state, id, limit, emit);
  }

  void _onNextPageRequested(LibraryNextPageRequested event, Emitter<LibraryState> emit) {
    final tab = state.tabs[event.bookmarkId];
    if (_closing ||
        event.bookmarkId != state.activeId ||
        tab is! LibraryTabReady ||
        !tab.isCurrent(state.queryFor(event.bookmarkId), state.dataRevision) ||
        !tab.data.page.hasMore) {
      _complete(event.done);
      return;
    }
    _beginRead(state, event.bookmarkId, tab.loadedLimit + 40, emit, done: event.done);
  }

  void _onSubscriptionFailed(_SubscriptionFailed event, Emitter<LibraryState> emit) {
    if (_closing ||
        (event.bookmarks && state.bookmarksStatus == LibraryBookmarksStatus.recovering)) {
      return;
    }
    emit(
      state.copyWith(
        bookmarksStatus: event.bookmarks ? LibraryBookmarksStatus.failure : state.bookmarksStatus,
        error: _failure(event.error, event.stackTrace),
        errorSequence: state.errorSequence + 1,
      ),
    );
  }

  void _put(String id, LibraryTabState tab, Emitter<LibraryState> emit) =>
      emit(state.copyWith(tabs: Map.unmodifiable({...state.tabs, id: tab})));

  void _beginRead(
    LibraryState intent,
    String id,
    int limit,
    Emitter<LibraryState> emit, {
    Completer<void>? done,
  }) {
    final loading = LibraryTabLoading(
      request: LibraryTabRequest(
        query: intent.queryFor(id),
        dataRevision: intent.dataRevision,
        limit: limit,
      ),
      data: intent.tabs[id]?.data,
    );
    emit(intent.copyWith(tabs: Map.unmodifiable({...intent.tabs, id: loading})));
    add(_ReadRequested(loading, done: done));
  }

  bool _ownsRead(LibraryTabLoading loading, Emitter<LibraryState> emit) =>
      !_closing &&
      !emit.isDone &&
      state.activeId == loading.request.query.bookmarkId &&
      identical(state.tabs[loading.request.query.bookmarkId], loading);

  Future<void> _onReadRequested(_ReadRequested event, Emitter<LibraryState> emit) async {
    try {
      final loading = event.loading;
      if (loading == null || !_ownsRead(loading, emit)) return;
      final request = loading.request;
      final query = request.query;
      // onEach is awaited but also ends on emitter cancellation. Unlike awaiting
      // the SQL Future alone, its finally runs while obsolete SQL is still held.
      await emit.onEach<LibraryPage>(
        _library
            .readQuery(
              LibraryQuery(
                bookmarkId: query.bookmarkId,
                text: query.text,
                locale: query.locale,
                sort: query.sort,
              ),
              limit: request.limit,
            )
            .asStream(),
        onData: (page) {
          if (!_ownsRead(loading, emit)) return;
          final previous = loading.data;
          var coherentPage = page;
          if (previous != null && previous.request.dataRevision == request.dataRevision) {
            final old = {for (final entry in previous.page.entries) entry.id: entry};
            coherentPage = LibraryPage([
              for (final entry in page.entries)
                if (old[entry.id] case final retained? when retained.revision == entry.revision)
                  retained
                else
                  entry,
            ], hasMore: page.hasMore);
          }
          final replacement =
              previous == null ||
              previous.request.query != request.query ||
              previous.request.dataRevision != request.dataRevision ||
              page.entries.length <= previous.page.entries.length;
          _put(
            query.bookmarkId,
            LibraryTabReady(
              LibraryTabData(
                page: coherentPage,
                request: request,
                dataset: (previous?.dataset ?? 0) + (replacement ? 1 : 0),
              ),
            ),
            emit,
          );
        },
        onError: (error, stack) {
          final failure = _failure(error, stack);
          if (!_ownsRead(loading, emit)) return;
          emit(
            state.copyWith(
              tabs: Map.unmodifiable({
                ...state.tabs,
                query.bookmarkId: LibraryTabFailure(
                  request: request,
                  failure: failure,
                  data: loading.data,
                ),
              }),
              error: failure,
              errorSequence: state.errorSequence + 1,
            ),
          );
        },
      );
    } finally {
      _complete(event.done);
    }
  }

  AppFailure _failure(Object error, StackTrace stackTrace) {
    if (error is AppFailure) return error;
    addError(error, stackTrace);
    return const UnknownFailure();
  }

  void _complete(Completer<void>? done) {
    if (done != null && !done.isCompleted) done.complete();
  }

  @override
  Future<void> close() async {
    final existing = _closeFuture;
    if (existing != null) return await existing;
    final completion = Completer<void>();
    _closeFuture = completion.future;
    Object? failure;
    StackTrace? failureStack;
    try {
      await _close();
    } on Object catch (error, stackTrace) {
      failure = error;
      failureStack = stackTrace;
    }
    try {
      await super.close();
    } on Object catch (error, stackTrace) {
      if (failure == null) {
        failure = error;
        failureStack = stackTrace;
      } else {
        addError(error, stackTrace);
      }
    }
    if (failure != null) {
      completion.completeError(failure, failureStack);
    } else {
      completion.complete();
    }
    return await completion.future;
  }

  Future<void> _close() async {
    _closing = true;
    Object? firstError;
    StackTrace? firstStack;
    Future<void> release(Future<void> Function() action) async {
      try {
        await action();
      } on Object catch (error, stackTrace) {
        if (firstError == null) {
          firstError = error;
          firstStack = stackTrace;
        } else {
          addError(error, stackTrace);
        }
      }
    }

    final updates = _updates;
    if (updates != null) await release(updates.cancel);
    final bookmarks = _bookmarks;
    if (bookmarks != null) await release(bookmarks.cancel);
    if (firstError != null) Error.throwWithStackTrace(firstError!, firstStack!);
  }
}
