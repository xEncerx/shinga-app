import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';

/// Immutable displayed dataset, distinct from the editable query.
final class SearchViewState {
  /// Captures one search intent and its incremental source snapshots.
  const SearchViewState({
    this.query = '',
    this.executedQuery,
    this.input,
    this.results = const [],
    this.history = const [],
    this.dataset = 0,
    this.replacing = false,
    this.failure,
  });

  /// Current editing identity.
  final String query;

  /// Query actually used by the displayed dataset.
  final String? executedQuery;

  /// Null means history, including after clearing active inputs.
  final CatalogSearchInput? input;

  /// Incremental results owned by the current session.
  final List<SourceSearchState> results;

  /// Only the selected scope's committed history.
  final List<SearchHistoryEntry> history;

  /// Changes on every replacement, even at equal result lengths.
  final int dataset;

  /// True while the prior session is draining.
  final bool replacing;

  /// Input rejection before a session could be opened.
  final SourceFailureReason? failure;

  /// A successful settled dataset may be captured when navigating away.
  bool get settled =>
      input != null &&
      !replacing &&
      failure == null &&
      results.isNotEmpty &&
      results.every((s) => !s.loading && s.failure == null);
}

/// Owns serialized replacement, stale guards and scope-safe history capture.
abstract class SearchCubit extends Cubit<SearchViewState> {
  /// Creates a caller-owned execution boundary.
  SearchCubit(this.catalog, this.repository, this.scope) : super(const SearchViewState()) {
    _history = repository.watch(scope).listen((entries) {
      if (!isClosed) _publish(history: entries);
    });
  }

  /// Existing typed source execution API.
  final SourceCatalog catalog;

  /// Durable app-owned history boundary.
  final SearchHistoryRepository repository;

  /// Logical persistence scope.
  final SearchScope scope;
  StreamSubscription<List<SearchHistoryEntry>>? _history;
  StreamSubscription<List<SourceSearchState>>? _results;
  SourceSearchSession? _session;
  Future<void> _tail = Future.value();
  Timer? _debounce;
  int _intent = 0;
  bool _closing = false;
  bool _captureOnSettlement = false;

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
        results: results ?? state.results,
        history: history ?? state.history,
        dataset: state.dataset,
        replacing: state.replacing,
        failure: state.failure,
      ),
    );
  }

  /// Updates editing state; subclasses decide whether edits execute.
  void edit(String query) => _publish(query: query);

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
    final closure = _session?.close();
    emit(
      SearchViewState(
        query: state.query,
        executedQuery: query,
        input: input.query == null && input.values.isEmpty && input.sort == null ? null : input,
        history: state.history,
        dataset: generation,
        replacing: true,
      ),
    );
    final recording = recordExplicitly && query != null
        ? repository.record(scope, query)
        : Future<void>.value();
    final operation = _tail.then((_) async {
      await closure;
      await _results?.cancel();
      _results = null;
      if (_closing || generation != _intent) return;
      _session = null;
      if (state.input == null) {
        emit(SearchViewState(query: state.query, history: state.history, dataset: generation));
        return;
      }
      try {
        final session = open(input);
        _session = session;
        _results = session.watch().listen((results) {
          if (_closing || generation != _intent) return;
          emit(
            SearchViewState(
              query: state.query,
              executedQuery: query,
              input: input,
              results: results,
              history: state.history,
              dataset: generation,
            ),
          );
          if (_captureOnSettlement && state.settled) {
            _captureOnSettlement = false;
            unawaited(capture());
          }
        });
      } on SourceFailureReason catch (failure) {
        if (!_closing && generation == _intent) {
          emit(
            SearchViewState(
              query: state.query,
              executedQuery: query,
              input: input,
              history: state.history,
              dataset: generation,
              failure: failure,
            ),
          );
        }
      }
    });
    _tail = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return Future.wait([operation, recording]);
  }

  /// Builds active inputs without applying schema defaults.
  CatalogSearchInput createInput();

  /// Opens the appropriate fixed source session.
  SourceSearchSession open(CatalogSearchInput input);

  /// Schedules a realtime replacement, never recording intermediate fragments.
  void debounce() {
    _debounce?.cancel();
    // Invalidate old capture eligibility as soon as the text changes.
    _debounce = Timer(const Duration(milliseconds: 400), execute);
  }

  /// Records only unchanged text corresponding to successfully settled results.
  Future<void> capture() async {
    if (!(_debounce?.isActive ?? false) &&
        state.settled &&
        state.query.trim() == state.executedQuery &&
        state.executedQuery != null) {
      await repository.record(scope, state.executedQuery!);
    }
  }

  /// Loads only the current source session and dataset.
  Future<void> loadMore(SourceReference source, int dataset) async {
    if (!_closing && dataset == state.dataset) await _session?.loadMore(source);
  }

  /// Removes one exact entry in the active scope.
  Future<void> deleteHistory(String query) => repository.delete(scope, query);

  /// Clears only active scope history.
  Future<void> clearHistory() => repository.clear(scope);

  @override
  Future<void> close() async {
    _closing = true;
    _intent++;
    _debounce?.cancel();
    await _session?.close();
    await _tail;
    await _results?.cancel();
    await _history?.cancel();
    await super.close();
  }
}

/// Explicit-submit global first-page search.
final class GlobalSearchCubit extends SearchCubit {
  /// Keeps global history independent of every source.
  GlobalSearchCubit(SourceCatalog catalog, SearchHistoryRepository repository)
    : super(catalog, repository, const SearchScope.global());

  @override
  CatalogSearchInput createInput() =>
      CatalogSearchInput(query: state.query.trim().isEmpty ? null : state.query.trim());

  @override
  SourceSearchSession open(CatalogSearchInput input) => catalog.openGlobalSearch(input.query!);
}

/// Debounced source search with separately applied selections.
final class SourceSearchCubit extends SearchCubit {
  /// Uses plugin identity for durable history, not installation identity.
  SourceSearchCubit(SourceCatalog catalog, SearchHistoryRepository repository, this.source)
    : super(catalog, repository, SearchScope.source(source.pluginId));

  /// Concrete installation used for execution only.
  final SourceReference source;
  Map<String, CatalogSearchValue> _values = const {};
  CatalogSortSelection? _sort;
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
    _values = draft.values;
    _sort = draft.sort;
    return execute(captureWhenSettled: true);
  }

  @override
  CatalogSearchInput createInput() => CatalogSearchInput(
    query: state.query.trim().isEmpty ? null : state.query.trim(),
    values: _values,
    sort: _sort,
  );

  @override
  SourceSearchSession open(CatalogSearchInput input) => catalog.openLocalSearch(source, input);
}
