import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';

part 'search_controller.freezed.dart';
part 'search_state.dart';

/// Owns serialized replacement, stale guards and scope-safe history capture.
abstract class SearchCubit extends Cubit<SearchViewState> {
  /// Creates a caller-owned execution boundary.
  SearchCubit(this.catalog, this.repository, this.scope) : super(const SearchViewState()) {
    _history = repository.watch(scope).listen(
      (entries) {
        if (!_closing && !isClosed) _publish(history: List.unmodifiable(entries));
      },
      onError: _report,
    );
  }

  /// Existing typed source execution API.
  final SourceCatalogApi catalog;

  /// Durable app-owned history boundary.
  final SearchHistoryRepository repository;

  /// Logical persistence scope.
  final SearchScope scope;
  StreamSubscription<List<SearchHistoryEntry>>? _history;
  StreamSubscription<List<SourceSearchState>>? _results;
  SourceSearchFlow? _session;
  Future<void> _tail = Future.value();
  Timer? _debounce;
  int _intent = 0;
  bool _closing = false;
  bool _captureOnSettlement = false;
  final Set<Future<void>> _pending = {};

  Future<void> _track(Future<void> work) {
    _pending.add(work);
    unawaited(
      work.then<void>(
        (_) {
          _pending.remove(work);
        },
        onError: (Object _, StackTrace _) {
          _pending.remove(work);
        },
      ),
    );
    return work;
  }

  void _report(Object error, StackTrace stack) => addError(error, stack);

  /// Observes work initiated by a synchronous UI or stream callback.
  void observe(Future<void> work) {
    unawaited(work.catchError(_report));
  }

  void _publish({
    String? query,
    List<SearchHistoryEntry>? history,
    List<SourceSearchState>? results,
  }) {
    emit(
      SearchViewState(
        query: query ?? state.query,
        executedQuery: state.executedQuery,
        input: state.input,
        appliedValues: state.appliedValues,
        appliedSort: state.appliedSort,
        results: results ?? state.results,
        history: history ?? state.history,
        dataset: state.dataset,
        replacing: state.replacing,
        failure: state.failure,
        historyFailure: state.historyFailure,
      ),
    );
  }

  /// Updates editing state; subclasses decide whether edits execute.
  void edit(String query) => _publish(query: query);

  /// Seeds an initial draft without scheduling a search.
  void prefill(String query) => _publish(query: query);

  /// Cancels any delayed realtime intent before explicit submission.
  Future<void> submit([String? query]) {
    _debounce?.cancel();
    if (query != null) _publish(query: query);
    return execute(recordExplicitly: true);
  }

  /// Applies the owner's current inputs to a fresh first page.
  Future<void> execute({bool recordExplicitly = false, bool captureWhenSettled = false}) {
    _debounce?.cancel();
    final generation = ++_intent;
    final input = createInput();
    final query = input.query;
    _captureOnSettlement = captureWhenSettled;
    // Close immediately: queued replacements must not keep old network work alive.
    final closure = _session?.close().then<(Object, StackTrace)?>(
      (_) => null,
      onError: (Object error, StackTrace stack) => (error, stack),
    );
    emit(
      SearchViewState(
        query: state.query,
        executedQuery: query,
        input: input.query == null && input.values.isEmpty && input.sort == null ? null : input,
        appliedValues: state.appliedValues,
        appliedSort: state.appliedSort,
        history: state.history,
        dataset: generation,
        replacing: true,
        historyFailure: state.historyFailure,
      ),
    );
    final recording = recordExplicitly && query != null
        ? _historyWork(() => repository.record(scope, query))
        : Future<void>.value();
    final operation = _tail
        .then((_) async {
          final closeFailure = await closure;
          if (closeFailure != null) {
            Error.throwWithStackTrace(closeFailure.$1, closeFailure.$2);
          }
          await _results?.cancel();
          _results = null;
          if (_closing || generation != _intent) return;
          _session = null;
          if (state.input == null) {
            emit(
              SearchViewState(
                query: state.query,
                appliedValues: state.appliedValues,
                appliedSort: state.appliedSort,
                history: state.history,
                dataset: generation,
                historyFailure: state.historyFailure,
              ),
            );
            return;
          }
          try {
            final session = open(input);
            _session = session;
            _results = session.watch().listen(
              (results) {
                if (_closing || generation != _intent) return;
                emit(
                  SearchViewState(
                    query: state.query,
                    executedQuery: query,
                    input: input,
                    appliedValues: state.appliedValues,
                    appliedSort: state.appliedSort,
                    results: results,
                    history: state.history,
                    dataset: generation,
                    historyFailure: state.historyFailure,
                  ),
                );
                if (_captureOnSettlement && state.settled) {
                  _captureOnSettlement = false;
                  observe(capture());
                }
              },
              onError: _report,
            );
          } on SourceFailureReason catch (failure) {
            if (!_closing && generation == _intent) {
              emit(
                SearchViewState(
                  query: state.query,
                  executedQuery: query,
                  input: input,
                  appliedValues: state.appliedValues,
                  appliedSort: state.appliedSort,
                  history: state.history,
                  dataset: generation,
                  failure: failure,
                  historyFailure: state.historyFailure,
                ),
              );
            }
          }
        })
        .catchError((Object error, StackTrace stack) {
          if (!_closing && generation == _intent) {
            emit(
              SearchViewState(
                query: state.query,
                executedQuery: query,
                input: input,
                appliedValues: state.appliedValues,
                appliedSort: state.appliedSort,
                history: state.history,
                dataset: generation,
                failure: const UnknownFailure(),
                historyFailure: state.historyFailure,
              ),
            );
          }
          Error.throwWithStackTrace(error, stack);
        });
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return _track(Future.wait([operation, recording]));
  }

  /// Builds active inputs without applying schema defaults.
  CatalogSearchInput createInput();

  /// Opens the appropriate fixed source session.
  SourceSearchFlow open(CatalogSearchInput input);

  /// Schedules a realtime replacement, never recording intermediate fragments.
  void debounce() {
    _debounce?.cancel();
    // Invalidate old capture eligibility as soon as the text changes.
    _debounce = Timer(const Duration(milliseconds: 400), () => observe(execute()));
  }

  /// Records only unchanged text corresponding to successfully settled results.
  Future<void> capture() => _track(_capture());

  Future<void> _capture() async {
    if (!(_debounce?.isActive ?? false) &&
        state.settled &&
        state.query.trim() == state.executedQuery &&
        state.executedQuery != null) {
      await _historyWork(() => repository.record(scope, state.executedQuery!));
    }
  }

  /// Loads only the current source session and dataset.
  Future<void> loadMore(SourceReference source, int dataset) async {
    if (!_closing && dataset == state.dataset) await _session?.loadMore(source);
  }

  /// Removes one exact entry in the active scope.
  Future<void> deleteHistory(String query) =>
      _track(_historyWork(() => repository.delete(scope, query)));

  /// Clears only active scope history.
  Future<void> clearHistory() => _track(_historyWork(() => repository.clear(scope)));

  Future<void> _historyWork(Future<void> Function() operation) async {
    if (!_closing && !isClosed && state.historyFailure != null) {
      emit(state.copyWith(historyFailure: null));
    }
    try {
      await operation();
    } on Object catch (error, stack) {
      _report(StateError('Search history operation failed (${error.runtimeType})'), stack);
      if (!_closing && !isClosed) {
        emit(state.copyWith(historyFailure: const UnknownFailure()));
      }
    }
  }

  @override
  Future<void> close() async {
    _closing = true;
    _intent++;
    _debounce?.cancel();
    Object? failure;
    StackTrace? failureStack;
    Future<void> finish(Future<void> Function() action) async {
      try {
        await action();
      } on Object catch (error, stack) {
        if (failure == null) {
          failure = error;
          failureStack = stack;
        } else {
          addError(error, stack);
        }
      }
    }

    await finish(() async {
      await _session?.close();
    });
    await finish(() => _tail);
    await finish(() async {
      await _results?.cancel();
    });
    await finish(() async {
      await _history?.cancel();
    });
    await finish(() async {
      await Future.wait(_pending.toList());
    });
    await finish(super.close);
    if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
  }
}

/// Explicit-submit global first-page search.
final class GlobalSearchCubit extends SearchCubit {
  /// Keeps global history independent of every source.
  GlobalSearchCubit(SourceCatalogApi catalog, SearchHistoryRepository repository)
    : super(catalog, repository, const SearchScope.global());

  @override
  CatalogSearchInput createInput() =>
      CatalogSearchInput(query: state.query.trim().isEmpty ? null : state.query.trim());

  @override
  SourceSearchFlow open(CatalogSearchInput input) => catalog.openGlobalSearch(input.query!);
}

/// Debounced source search with separately applied selections.
final class SourceSearchCubit extends SearchCubit {
  /// Uses plugin identity for durable history, not installation identity.
  SourceSearchCubit(SourceCatalogApi catalog, SearchHistoryRepository repository, this.source)
    : super(catalog, repository, SearchScope.source(source.pluginId));

  /// Concrete installation used for execution only.
  final SourceReference source;
  final PluginCancellationController _schemaCancellation = PluginCancellationController();

  /// Acquires source-owned filter declarations with page-lifetime cancellation.
  Future<SourceResult<CatalogSearchSchema>> schema() =>
      catalog.getSearchSchema(source, cancellation: _schemaCancellation.token);

  @override
  Future<void> close() {
    _schemaCancellation.cancel();
    return super.close();
  }

  @override
  void edit(String query) {
    super.edit(query);
    debounce();
  }

  /// Publishes a modal draft atomically and bypasses pending debounce.
  Future<void> apply(CatalogSearchInput draft) {
    emit(
      SearchViewState(
        query: state.query,
        executedQuery: state.executedQuery,
        input: state.input,
        appliedValues: Map.unmodifiable(draft.values),
        appliedSort: draft.sort,
        results: state.results,
        history: state.history,
        dataset: state.dataset,
        replacing: state.replacing,
        failure: state.failure,
        historyFailure: state.historyFailure,
      ),
    );
    return execute(captureWhenSettled: true);
  }

  @override
  CatalogSearchInput createInput() => CatalogSearchInput(
    query: state.query.trim().isEmpty ? null : state.query.trim(),
    values: state.appliedValues,
    sort: state.appliedSort,
  );

  @override
  SourceSearchFlow open(CatalogSearchInput input) => catalog.openLocalSearch(source, input);
}
