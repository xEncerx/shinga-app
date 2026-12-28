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

/// Coordinates one logical or UUID address, personal edits and reader sessions.
final class TitleDetailCubit extends Cubit<TitleDetailState> {
  /// Borrows the local library and its source acquisition capability.
  TitleDetailCubit({required this._library}) : super(const _TitleDetailState(null));
  final LibraryApplication _library;
  StreamSubscription<TitleObservation>? _subscription;
  final _ready = Completer<void>();
  SourceKey? _source;
  bool _closing = false;
  LibraryId? _savedId;
  bool _readFailed = false;
  Future<void>? _closeFuture;
  Future<void>? _mutationWork;
  Future<void>? _ratingWork;
  PluginCancellationController? _acquisition;
  PluginCancellationController? _reader;
  final _requests = <Future<void>>{};

  /// Follows a logical source even when its previous member transfers away.
  Future<void> load(TitleDetailTarget target) async {
    if (_subscription != null || _closing) return;
    final Stream<TitleObservation> stream;
    switch (target) {
      case SavedTitleDetailTarget(:final id):
        _savedId = LibraryId(id);
        stream = _library.store.watchTitle(id: _savedId);
      case SourceTitleDetailTarget(:final reference):
        _source = SourceKey(reference.source.pluginId, reference.titleId);
        stream = _library.store.watchTitle(key: _source);
    }
    _follow(stream);
    await _ready.future;
  }

  void _follow(Stream<TitleObservation> stream) {
    _subscription = stream.listen(
      _observe,
      onError: (Object error, StackTrace stack) {
        if (!_closing) {
          _readFailed = true;
          emit(
            state.copyWith(
              error: _failure(error, stack),
              status: TitleDetailStatus.failure,
              bookmarksLoading: false,
            ),
          );
        }
        _settle();
      },
      onDone: _settle,
    );
  }

  void _settle() {
    if (!_ready.isCompleted) _ready.complete();
  }

  void _observe(TitleObservation observation) {
    if (_closing) return;
    final recovering = _readFailed;
    _readFailed = false;
    final previous = state.data;
    final entry = observation.entry;
    final intent = state._ratingIntent;
    final blocked = entry == null && observation.membership.occupied;
    final key = _source ?? previous?.sourceDetails.key;
    if (_source == null && entry == null && key != null) {
      _source = key;
      _savedId = null;
      unawaited(_subscription?.cancel());
      _follow(_library.store.watchTitle(key: key));
      return;
    }
    final data = entry != null
        ? identical(entry, previous?.entry)
              ? previous
              : TitleDetailData.saved(entry, previous: previous?.metadata)
        : blocked || previous == null || previous.sourceDetails.key != key
        ? null
        : previous.entry == null
        ? previous
        : TitleDetailData.source(previous.sourceDetails);
    if (blocked || previous?.entry?.target.binding != entry?.target.binding) {
      _acquisition?.cancel();
      _acquisition = null;
    }
    final pending = intent != null && entry != null && intent.pendingAt(entry);
    final missing = entry == null && key == null;
    final keepAcquisition =
        !recovering &&
        !blocked &&
        !missing &&
        identical(previous?.entry, entry) &&
        (_acquisition != null || state.status == TitleDetailStatus.failure);
    emit(
      state.copyWith(
        data: data,
        bookmarks: observation.directory.bookmarks,
        bookmarksLoading: false,
        deletion: observation.deletion,
        blocked: blocked ? observation.membership : null,
        conflict: observation.membership is Membership$Ambiguous ? observation.deletion?.key : null,
        ratingIntent: pending ? intent : null,
        ratingError: previous?.entry?.id == entry?.id ? state.ratingError : null,
        status: missing
            ? TitleDetailStatus.failure
            : keepAcquisition
            ? state.status
            : TitleDetailStatus.loaded,
        error: missing
            ? const LibraryEntryMissing('saved')
            : keepAcquisition
            ? state.error
            : null,
      ),
    );
    if (!blocked && data == null && key != null) {
      if (!keepAcquisition) unawaited(refresh().whenComplete(_settle));
    } else {
      _settle();
    }
  }

  AppFailure _failure(Object error, StackTrace stack) {
    if (error is Error) addError(error, stack);
    return libraryFailure(error);
  }

  Future<T> _track<T>(Future<T> request) {
    final settled = request.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _requests.add(settled);
    unawaited(settled.whenComplete(() => _requests.remove(settled)));
    return request;
  }

  /// Retains saved content during acquisition and rejects late results.
  Future<void> refresh() {
    final key = state.data?.sourceDetails.key ?? _source;
    if (_closing || _acquisition != null) return Future.value();
    if (_readFailed || key == null && _savedId != null) {
      _readFailed = false;
      emit(state.copyWith(status: TitleDetailStatus.loading, error: null));
      unawaited(_subscription?.cancel());
      _follow(_library.store.watchTitle(key: _source, id: _savedId));
      return Future.value();
    }
    if (key == null || state.blocked != null) return Future.value();
    final token = PluginCancellationController();
    _acquisition = token;
    return _track(_refresh(key, token));
  }

  Future<void> _refresh(SourceKey key, PluginCancellationController token) async {
    final entry = state.data?.entry;
    emit(state.copyWith(status: TitleDetailStatus.loading, error: null));
    try {
      if (entry != null) {
        await _library.refresh(entry.target, cancellation: token.token);
        if (!_closing && identical(token, _acquisition)) {
          emit(state.copyWith(status: TitleDetailStatus.loaded));
        }
      } else {
        final source = await _library.preview(key, cancellation: token.token);
        if (!_closing && identical(token, _acquisition)) {
          emit(
            state.copyWith(data: TitleDetailData.source(source), status: TitleDetailStatus.loaded),
          );
        }
      }
    } on Object catch (error, stack) {
      if (!_closing && identical(token, _acquisition)) {
        emit(state.copyWith(status: TitleDetailStatus.failure, error: _failure(error, stack)));
      }
    } finally {
      if (identical(token, _acquisition)) _acquisition = null;
    }
  }

  Future<void> _submit(Object session, Future<void> Function() action) {
    if (_closing || _mutationWork != null) return Future.value();
    return _mutationWork = _mutate(session, action).whenComplete(() => _mutationWork = null);
  }

  Future<void> _mutate(Object session, Future<void> Function() action) async {
    emit(state.copyWith(mutation: TitleMutation$Pending(session)));
    try {
      await action();
      if (!_closing) emit(state.copyWith(mutation: TitleMutation$Success(session)));
    } on Object catch (error, stack) {
      if (!_closing) {
        emit(state.copyWith(mutation: TitleMutation$Failure(session, _failure(error, stack))));
      }
    }
  }

  /// Saves only the captured note.
  Future<void> submitNote(Object session, EntryTarget target, String value) =>
      _submit(session, () => _library.store.note(target, value));

  /// Writes changed markers only, retaining the current saved URL and untouched marker.
  Future<void> submitCheckpoint(
    Object session,
    EntryTarget target,
    String? chapter,
    String? volume,
  ) => _submit(session, () async {
    if (chapter != null || volume != null) {
      await _library.store.checkpoint(target, chapter: chapter, volume: volume);
    }
  });

  /// An explicit manual save also advances intent for the same value.
  Future<void> submitReadUrl(Object session, EntryTarget target, String? value) =>
      _submit(session, () => _library.store.saveUrl(target, value));

  /// Rechecks the original URL and intent stamp at the writer.
  Future<void> submitReturnedUrl(
    Object session,
    EntryTarget target,
    Progress progress,
    String value,
  ) => _submit(
    session,
    () => _library.store.readerResult((
      target: target,
      progress: progress,
    ), value.isEmpty ? null : value),
  );

  /// Never converts an attempted addition into an assignment to a new winner.
  Future<void> submitBookmark(Object session, EntryTarget? target, String bookmarkId) =>
      _submit(session, () async {
        if (target == null) {
          final key = state.data?.sourceDetails.key;
          if (key == null || state.data?.entry != null) throw WriteFailure.occupied;
          await _library.add(key, bookmarkId: bookmarkId);
        } else {
          await _library.store.assign(target, LibraryId(bookmarkId));
        }
      });

  /// Deletes exactly the distinct UUIDs shown by the confirmation dialog.
  Future<void> submitRemove(Object session, DeletionSelection selection) =>
      _submit(session, () => _library.store.remove(selection));

  /// Checks the original binding and URL evidence after lookup or navigation.
  bool isCurrentReader(TitleDetailData opened) {
    final current = state.data;
    final entry = current?.entry;
    final original = opened.entry;
    return !_closing &&
        current?.sourceDetails.key == opened.sourceDetails.key &&
        entry?.id == original?.id &&
        entry?.target.binding == original?.target.binding &&
        (original == null ||
            entry!.userState.progress.acceptsUrlResult(original.userState.progress));
  }

  /// Resolves saved URL, currently installed source URL, then web search.
  Future<String?> resolveReadUrl(String title) async {
    final opened = state.data;
    if (_closing || opened == null) return null;
    _reader?.cancel();
    _reader = null;
    final saved = opened.entry?.userState.progress.url;
    if (saved != null && saved.isNotEmpty) return saved;
    final token = PluginCancellationController();
    _reader = token;
    try {
      final result = await _track(_library.readUrl(opened.sourceDetails.key, token.token));
      if (!identical(token, _reader) || !isCurrentReader(opened)) return null;
      return switch (result) {
        SourceSuccess<Uri>(:final value) => value.toString(),
        SourceFailure<Uri>() || SourceUnsupported<Uri>() => buildGoogleSearchUrl(title),
      };
    } finally {
      if (identical(token, _reader)) _reader = null;
    }
  }

  /// Publishes the latest nullable intent, retaining it until watch acknowledgement.
  void rate(int? value) {
    final entry = state.data?.entry;
    if (_closing || entry == null || state.displayedRating == value) return;
    emit(state.copyWith(ratingIntent: _RatingIntent(entry.target, value), ratingError: null));
    _ratingWork ??= _saveRatings();
  }

  Future<void> _saveRatings() async {
    try {
      while (true) {
        final intent = state._ratingIntent;
        if (intent == null || intent.commit != null) return;
        try {
          final commit = await _library.store.rate(intent.target, intent.value);
          if (!identical(intent, state._ratingIntent)) continue;
          if (_closing) return;
          final saved = _RatingIntent(intent.target, intent.value, commit);
          final entry = state.data?.entry;
          emit(
            state.copyWith(
              ratingIntent:
                  entry != null &&
                      saved.pendingAt(entry) &&
                      commit.stream == _library.store.streamId
                  ? saved
                  : null,
            ),
          );
        } on Object catch (error, stack) {
          if (!identical(intent, state._ratingIntent)) continue;
          if (_closing) {
            addError(error, stack);
            return;
          }
          emit(state.copyWith(ratingIntent: null, ratingError: _failure(error, stack)));
        }
      }
    } finally {
      _ratingWork = null;
    }
  }

  @override
  Future<void> close() => _closeFuture ??= _close().whenComplete(() => super.close());
  Future<void> _close() async {
    _closing = true;
    _settle();
    await Future.wait<void>([
      if (_acquisition case final token?) Future.sync(token.cancel),
      if (_reader case final reader?) Future.sync(reader.cancel),
      ?_subscription?.cancel(),
      ..._requests,
      ?_ratingWork,
      ?_mutationWork,
    ]);
  }
}
