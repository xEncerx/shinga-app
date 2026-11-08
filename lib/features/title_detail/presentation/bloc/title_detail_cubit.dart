import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/domain/failures/app_failure.dart';
import 'package:shinga/features/features.dart';

part 'title_detail_state.dart';

/// Coordinates source requests, committed membership, and personal rating intent.
final class TitleDetailCubit extends Cubit<TitleDetailState> {
  /// Watches the dictionary independently of title acquisition.
  TitleDetailCubit({required this._library, required this._catalog})
    : super(const TitleDetailState._(null)) {
    _bookmarks = _library.bookmarks.watch().listen(
      (values) =>
          _publish(state.copyWith(bookmarks: List.unmodifiable(values), bookmarksLoading: false)),
      onError: (Object error) =>
          _publish(state.copyWith(bookmarksLoading: false, bookmarksError: _failure(error))),
    );
  }

  final LibraryApplication _library;
  final SourceCatalog _catalog;
  late final StreamSubscription<List<LibraryBookmark>> _bookmarks;
  StreamSubscription<LibraryEntry?>? _entry;
  StreamSubscription<Map<LibraryKey, String>>? _membership;
  String? _entryId;
  TitleDetailTarget? _target;
  PluginCancellationController? _cancellation;
  Future<void>? _request;
  Future<void>? _membershipRequest;
  int _membershipRevision = 0;
  bool _closing = false;
  bool _ratingSaving = false;

  AppFailure _failure(Object error) => error is AppFailure ? error : const UnknownFailure();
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
        onError: (Object error) => _publish(state.copyWith(error: _failure(error))),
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
      } on Object catch (error) {
        _publish(state.copyWith(error: _failure(error)));
      }
    } while (!_closing && !isClosed && revision != _membershipRevision);
  }

  Future<void> _observe(String id) async {
    if (_entryId == id) return;
    _publish(state.copyWith(ratingIntent: null, ratingError: null));
    _entryId = id;
    await _entry?.cancel();
    if (_closing || isClosed || _entryId != id) return;
    final ready = Completer<void>();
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
          onError: (Object error) {
            if (_entryId == id) _publish(state.copyWith(error: _failure(error)));
            if (!ready.isCompleted) ready.completeError(error);
          },
          onDone: () {
            if (!ready.isCompleted) ready.complete();
          },
        );
    await ready.future;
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
    } on Object catch (error) {
      if (!_closing && !isClosed) {
        _publish(state.copyWith(status: TitleDetailStatus.failure, error: _failure(error)));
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

  /// Resolves the URL for reading the current title.
  Future<String> resolveReadUrl(String title) async {
    final data = state.data!;
    final savedUrl = data.entry?.userState.readUrl;
    if (savedUrl != null && savedUrl.isNotEmpty) return savedUrl;
    final result = await _catalog.getInitialReadUrl(data.sourceDetails.preview.reference);
    return switch (result) {
      SourceSuccess<Uri>(:final value) => value.toString(),
      SourceUnsupported<Uri>() || SourceFailure<Uri>() => buildGoogleSearchUrl(title),
    };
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
    if (!_ratingSaving) unawaited(_saveRatings());
  }

  Future<void> _saveRatings() async {
    _ratingSaving = true;
    try {
      while (!_closing && !isClosed) {
        final intent = state._ratingIntent;
        if (intent == null || intent.committedRevision != null) break;
        try {
          final revision = await _library.edits.rating(intent.membershipId, intent.value);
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
        } on Object catch (error) {
          if (!_closing && !isClosed && identical(state._ratingIntent, intent)) {
            _publish(state.copyWith(ratingIntent: null, ratingError: _failure(error)));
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
    _closing = true;
    _cancellation?.cancel();
    await _bookmarks.cancel();
    await _membership?.cancel();
    await _entry?.cancel();
    await super.close();
  }
}
