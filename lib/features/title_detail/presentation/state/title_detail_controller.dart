import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/reader/utils/utils.dart';
import 'package:shinga/features/titles/titles.dart';

part 'title_detail_state.dart';

/// Coordinates source requests, committed membership, and personal rating intent.
final class TitleDetailCubit extends Cubit<TitleDetailState> {
  /// Watches the dictionary independently of title acquisition.
  TitleDetailCubit({required this._library, required this._catalog})
    : super(const _TitleDetailState(null)) {
    _bookmarks = _library.bookmarks.watch().listen(
      (values) =>
          _publish(state.copyWith(bookmarks: List.unmodifiable(values), bookmarksLoading: false)),
      onError: (Object error, StackTrace stackTrace) => _publish(
        state.copyWith(bookmarksLoading: false, bookmarksError: _failure(error, stackTrace)),
      ),
    );
  }

  final LibraryApplication _library;
  final SourceCatalogApi _catalog;
  // Cancelled in _close().
  // ignore: cancel_subscriptions
  late final StreamSubscription<List<LibraryBookmark>> _bookmarks;
  StreamSubscription<LibraryEntry?>? _entry;
  Completer<void>? _entryReady;
  // Cancelled in _close().
  // ignore: cancel_subscriptions
  StreamSubscription<Map<LibraryKey, String>>? _membership;
  String? _entryId;
  TitleDetailTarget? _target;
  PluginCancellationController? _cancellation;
  Future<void>? _request;
  PluginCancellationController? _readCancellation;
  final Map<PluginCancellationController, Future<void>> _readRequests = {};
  Future<void>? _membershipRequest;
  int _membershipRevision = 0;
  bool _closing = false;
  Future<void>? _ratingWork;
  Future<void>? _closeFuture;
  bool _ratingSaving = false;

  AppFailure _failure(Object error, StackTrace stackTrace) {
    if (error is AppFailure) return error;
    addError(error, stackTrace);
    return const UnknownFailure();
  }

  void _publish(TitleDetailState value) {
    if (!_closing && !isClosed) emit(value);
  }

  /// Resolves a source address or a single saved membership.
  Future<void> load(TitleDetailTarget target) async {
    if (_target != null) return;
    _target = target;
    await _runRequest(refresh: false);
    if (_closing || isClosed) return;
    if (target case SourceTitleDetailTarget(:final reference)) {
      final key = LibraryKey(reference.source.pluginId, reference.titleId);
      _membership = _library.watchBookmarkRefs([key]).listen(
        (refs) {
          if (refs.containsKey(key) && _entryId == null) unawaited(_resolveMembership(key));
        },
        onError: (Object error, StackTrace stackTrace) =>
            _publish(state.copyWith(error: _failure(error, stackTrace))),
      );
    }
  }

  Future<void> _resolveMembership(LibraryKey key) {
    _membershipRevision++;
    return _membershipRequest ??= _reconcileMembership(key).whenComplete(() {
      _membershipRequest = null;
    });
  }

  Future<void> _reconcileMembership(LibraryKey key) async {
    int revision;
    do {
      revision = _membershipRevision;
      try {
        final found = (await _library.refs([key]))[key];
        if (_closing || isClosed) return;
        if (found != null) await _observe(found.id);
      } on Object catch (error, stackTrace) {
        _publish(state.copyWith(error: _failure(error, stackTrace)));
      }
    } while (!_closing && !isClosed && revision != _membershipRevision);
  }

  Future<void> _observe(String id) async {
    if (_entryId == id) {
      await _entryReady?.future;
      return;
    }
    _publish(state.copyWith(ratingIntent: null, ratingError: null));
    _entryId = id;
    final previousReady = _entryReady;
    if (previousReady != null && !previousReady.isCompleted) previousReady.complete();
    await _entry?.cancel();
    if (_closing || isClosed || _entryId != id) return;
    final ready = Completer<void>();
    _entryReady = ready;
    _entry = _library
        .watchEntry(id)
        .listen(
          (entry) {
            if (_closing || isClosed || _entryId != id) return;
            if (entry == null) {
              _entryId = null;
              final previous = state.data;
              _publish(
                state.copyWith(
                  data: previous == null ? null : TitleDetailData.source(previous.sourceDetails),
                  ratingIntent: null,
                  ratingError: null,
                  status: TitleDetailStatus.loaded,
                ),
              );
              if (_target case SourceTitleDetailTarget(:final reference)) {
                unawaited(
                  _resolveMembership(LibraryKey(reference.source.pluginId, reference.titleId)),
                );
              }
            } else {
              final intent = state._ratingIntent;
              final revision = intent?.committedRevision;
              final pending =
                  intent?.membershipId == entry.id &&
                  (revision == null || entry.revision < revision);
              final previous = state.data;
              _publish(
                state.copyWith(
                  data: TitleDetailData.saved(entry, previous: previous?.metadata),
                  ratingIntent: pending ? intent : null,
                  ratingError: previous?.entry?.id == entry.id ? state.ratingError : null,
                ),
              );
            }
            if (!ready.isCompleted) ready.complete();
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!ready.isCompleted) {
              ready.completeError(error, stackTrace);
            } else if (_entryId == id) {
              _publish(state.copyWith(error: _failure(error, stackTrace)));
            }
          },
          onDone: () {
            if (!ready.isCompleted) ready.complete();
          },
        );
    try {
      await ready.future;
    } finally {
      if (identical(_entryReady, ready)) _entryReady = null;
    }
  }

  /// Refreshes once while retaining visible metadata and concurrent personal edits.
  Future<void> refresh() => _runRequest(refresh: true);

  Future<void> _runRequest({required bool refresh}) {
    final active = _request;
    if (active != null) return active;
    return _startRequest(() => _fetch(refresh: refresh));
  }

  Future<void> _startRequest(Future<void> Function() body) {
    final work = body();
    late final Future<void> settled;
    settled = work.then<void>(
      (_) {
        if (identical(_request, settled)) _request = null;
      },
      onError: (Object _, StackTrace _) {
        if (identical(_request, settled)) _request = null;
      },
    );
    _request = settled;
    return work;
  }

  Future<void> _fetch({required bool refresh}) async {
    final target = _target;
    if (target == null || _closing || isClosed) return;
    final cancellation = PluginCancellationController();
    _cancellation = cancellation;
    _publish(state.copyWith(status: TitleDetailStatus.loading, error: null));
    try {
      var id = _entryId;
      if (id == null) {
        switch (target) {
          case SavedTitleDetailTarget(:final id):
            await _observe(id);
          case SourceTitleDetailTarget(:final reference):
            final key = LibraryKey(reference.source.pluginId, reference.titleId);
            await _resolveMembership(key);
        }
        if (_closing || isClosed) return;
        id = _entryId;
      }
      if (id != null) {
        if (refresh) await _library.refresh(id, cancellation: cancellation.token);
      } else if (target case SourceTitleDetailTarget(:final reference)) {
        final result = await _catalog.getTitle(reference, cancellation: cancellation.token);
        if (_closing || isClosed) return;
        switch (result) {
          case SourceSuccess<CatalogTitleDetails>(:final value):
            if (_entryId == null) _publish(state.copyWith(data: TitleDetailData.source(value)));
          case SourceFailure<CatalogTitleDetails>(:final reason):
            throw reason;
          case SourceUnsupported<CatalogTitleDetails>():
            throw const SourceTitleUnsupported();
        }
      } else {
        throw LibraryEntryMissing((target as SavedTitleDetailTarget).id);
      }
      if (!_closing && !isClosed) {
        _publish(state.copyWith(status: TitleDetailStatus.loaded));
      }
    } on Object catch (error, stackTrace) {
      final failure = _failure(error, stackTrace);
      if (!_closing && !isClosed) {
        _publish(state.copyWith(status: TitleDetailStatus.failure, error: failure));
      }
    }
  }

  String _requireId(String expected) {
    if (_entryId != expected || _closing || isClosed) throw LibraryEntryMissing(expected);
    return expected;
  }

  /// Creates membership or changes only the selected bookmark.
  Future<void> bookmark(String bookmarkId) async {
    while (_entryId == null && _request != null && !_closing && !isClosed) {
      await _request;
    }
    if (_closing || isClosed) throw StateError('Title detail is closed');
    final id = _entryId;
    if (id != null) {
      await _library.edits.bookmark(id, bookmarkId);
    } else {
      await _startRequest(() async {
        final reference = state.data!.sourceDetails.preview.reference;
        final saved = await _library.addOrBookmark(
          LibraryKey(reference.source.pluginId, reference.titleId),
          bookmarkId: bookmarkId,
        );
        if (!_closing && !isClosed) await _observe(saved);
      });
    }
  }

  /// Permanently removes the currently observed membership and its personal data.
  Future<void> remove(String id) async => await _library.remove(_requireId(id));

  /// Resolves the URL, or returns null when this request is no longer current.
  Future<String?> resolveReadUrl(String title) async {
    if (_closing || isClosed) return null;
    final data = state.data!;
    final savedUrl = data.entry?.userState.readUrl;
    _readCancellation?.cancel();
    _readCancellation = null;
    if (savedUrl != null && savedUrl.isNotEmpty) return savedUrl;
    final cancellation = PluginCancellationController();
    _readCancellation = cancellation;
    final work = _catalog.getInitialReadUrl(
      data.sourceDetails.preview.reference,
      cancellation: cancellation.token,
    );
    final settled = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _readRequests[cancellation] = settled;
    try {
      final result = await work;
      if (_closing ||
          isClosed ||
          !identical(_readCancellation, cancellation) ||
          state.data?.entry?.id != data.entry?.id ||
          state.data?.entry?.userState.readUrl != savedUrl ||
          state.data?.sourceDetails.preview.reference != data.sourceDetails.preview.reference) {
        return null;
      }
      return switch (result) {
        SourceSuccess<Uri>(:final value) => value.toString(),
        SourceUnsupported<Uri>() || SourceFailure<Uri>() => buildGoogleSearchUrl(title),
      };
    } finally {
      if (identical(_readCancellation, cancellation)) _readCancellation = null;
      unawaited(_readRequests.remove(cancellation));
    }
  }

  /// Saves the optional reading URL without source normalization.
  Future<void> readUrl(String id, String? value) => _library.edits.readUrl(_requireId(id), value);

  /// Publishes both manual checkpoint strings atomically.
  Future<void> checkpoint(String id, String chapter, String volume) =>
      _library.edits.checkpoint(_requireId(id), chapter: chapter, volume: volume);

  /// Saves the complete raw Markdown note, including an empty clear.
  Future<void> note(String id, String value) => _library.edits.note(_requireId(id), value);

  /// Displays membership-bound nullable intent and persists the latest selection.
  void rate(int? value) {
    final id = _entryId;
    if (id == null || _closing || isClosed || state.displayedRating == value) return;
    _publish(state.copyWith(ratingIntent: _RatingIntent(id, value), ratingError: null));
    if (!_ratingSaving) {
      _ratingWork = _saveRatings();
      unawaited(_ratingWork);
    }
  }

  Future<void> _saveRatings() async {
    _ratingSaving = true;
    try {
      while (!isClosed) {
        final intent = state._ratingIntent;
        if (intent == null || intent.committedRevision != null) break;
        try {
          final revision = await _library.edits.rating(intent.membershipId, intent.value);
          if (_closing && identical(state._ratingIntent, intent)) break;
          if (!_closing && !isClosed && identical(state._ratingIntent, intent)) {
            final entry = state.data?.entry;
            _publish(
              state.copyWith(
                ratingIntent: entry?.id == intent.membershipId && entry!.revision >= revision
                    ? null
                    : intent.committed(revision),
              ),
            );
          }
        } on Object catch (error, stackTrace) {
          if (_closing && identical(state._ratingIntent, intent)) {
            addError(error, stackTrace);
            break;
          }
          final failure = _failure(error, stackTrace);
          if (!_closing && !isClosed && identical(state._ratingIntent, intent)) {
            _publish(state.copyWith(ratingIntent: null, ratingError: failure));
          }
        }
      }
    } finally {
      _ratingSaving = false;
    }
  }

  /// Cancels subscriptions and prevents late source publication.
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
    final cancellation = _cancellation;
    final readRequests = Map.of(_readRequests);
    final ready = _entryReady;
    if (ready != null && !ready.isCompleted) ready.complete();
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

    if (cancellation != null) await release(() async => cancellation.cancel());
    for (final readCancellation in readRequests.keys) {
      await release(() async => readCancellation.cancel());
    }

    await release(_bookmarks.cancel);
    final membership = _membership;
    if (membership != null) await release(membership.cancel);
    final entry = _entry;
    if (entry != null) await release(entry.cancel);
    final request = _request;
    if (request != null) await release(() => request);
    for (final readRequest in readRequests.values) {
      await release(() => readRequest);
    }
    final membershipWork = _membershipRequest;
    if (membershipWork != null) await release(() => membershipWork);
    final ratingWork = _ratingWork;
    if (ratingWork != null) await release(() => ratingWork);
    if (firstError != null) Error.throwWithStackTrace(firstError!, firstStack!);
  }
}
