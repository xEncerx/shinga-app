import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';
import 'package:shinga/features/search/presentation/state/search_controller.dart';

const _source = SourceReference(pluginId: 'source', installationId: 'installation');

final class _History implements SearchHistoryRepository {
  final recorded = <String>[];
  @override
  Stream<List<SearchHistoryEntry>> watch(SearchScope scope) => const Stream.empty();
  @override
  Future<void> record(SearchScope scope, String query) async => recorded.add(query);
  @override
  Future<void> delete(SearchScope scope, String query) async {}
  @override
  Future<void> clear(SearchScope scope) async {}
}

final class _FailHistory implements SearchHistoryRepository {
  @override
  Stream<List<SearchHistoryEntry>> watch(SearchScope scope) => const Stream.empty();
  @override
  Future<void> record(SearchScope scope, String query) async => throw StateError('write failed');
  @override
  Future<void> delete(SearchScope scope, String query) async {}
  @override
  Future<void> clear(SearchScope scope) async {}
}

final class _Flow implements SourceSearchFlow {
  _Flow(this.input);
  @override
  final CatalogSearchInput input;
  final updates = StreamController<List<SourceSearchState>>.broadcast(sync: true);
  int pages = 0;
  int closes = 0;
  @override
  List<SourceSearchState> get states => const [];
  @override
  Stream<List<SourceSearchState>> watch() => updates.stream;
  @override
  Future<void> loadMore(SourceReference source) async {
    pages++;
  }

  @override
  Future<void> close() async {
    closes++;
  }
}

final class _Catalog implements SourceCatalogApi {
  final flows = <_Flow>[];
  @override
  SourceSearchFlow openGlobalSearch(String query) {
    final flow = _Flow(CatalogSearchInput(query: query));
    flows.add(flow);
    return flow;
  }

  @override
  SourceSearchFlow openLocalSearch(SourceReference source, CatalogSearchInput input) {
    final flow = _Flow(input);
    flows.add(flow);
    return flow;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('failed history writes leave the active search and capture usable', () async {
    final catalog = _Catalog();
    final controller = GlobalSearchCubit(catalog, _FailHistory());
    await controller.submit('query');
    expect(catalog.flows.single.input.query, 'query');
    expect(controller.state.historyFailure, isNotNull);
    catalog.flows.single.updates.add([
      SourceSearchState(source: _source, items: const [], loading: false, hasMore: false),
    ]);
    await controller.capture();
    expect(controller.state.results.single.source, _source);
    expect(controller.state.historyFailure, isNotNull);
    await controller.close();
    await catalog.flows.single.updates.close();
  });

  testWidgets('global edits wait for explicit submit; stale page requests are rejected', (
    tester,
  ) async {
    final catalog = _Catalog();
    final history = _History();
    final controller = GlobalSearchCubit(catalog, history)..edit('first');
    addTearDown(() async {
      await controller.close();
      for (final flow in catalog.flows) {
        await flow.updates.close();
      }
    });
    await tester.pump(const Duration(seconds: 1));
    expect(catalog.flows, isEmpty);
    await tester.runAsync(controller.submit);
    final first = catalog.flows.single;
    final oldDataset = controller.state.dataset;
    controller.edit('second');
    expect(controller.state.executedQuery, 'first');
    await tester.runAsync(controller.submit);
    expect(first.closes, greaterThan(0));
    expect(catalog.flows.last.input.query, 'second');
    await tester.runAsync(() => controller.loadMore(_source, oldDataset));
    expect(catalog.flows.last.pages, 0);
    await tester.runAsync(() => controller.loadMore(_source, controller.state.dataset));
    expect(catalog.flows.last.pages, 1);
    expect(history.recorded, ['first', 'second']);
  });

  testWidgets('local debounce uses applied filters and reset removes them', (tester) async {
    final catalog = _Catalog();
    final controller = SourceSearchCubit(catalog, _History(), _source)..edit('a');
    addTearDown(() async {
      await controller.close();
      for (final flow in catalog.flows) {
        await flow.updates.close();
      }
    });
    await tester.pump(const Duration(milliseconds: 200));
    controller.edit('ab');
    await tester.pump(const Duration(milliseconds: 399));
    expect(catalog.flows, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(catalog.flows.single.input.query, 'ab');
    const chosen = CatalogBooleanValue(false);
    await tester.runAsync(
      () => controller.apply(CatalogSearchInput(values: {'available': chosen})),
    );
    expect(controller.state.appliedValues['available'], same(chosen));
    expect(catalog.flows.last.input.values['available'], same(chosen));
    await tester.runAsync(() => controller.apply(CatalogSearchInput()));
    expect(controller.state.appliedValues, isEmpty);
    expect(catalog.flows.last.input.values, isEmpty);
  });

  test('replacement ignores prior flow updates and keeps the current paging outcome', () async {
    final catalog = _Catalog();
    final controller = SourceSearchCubit(catalog, _History(), _source);
    await controller.submit('first');
    final first = catalog.flows.single;
    await controller.submit('second');
    final current = catalog.flows.last;
    final failedPage = SourceSearchState(
      source: _source,
      items: const [],
      loading: false,
      hasMore: true,
      failure: const SourceFailure<void>(SourceTimedOut()),
    );
    current.updates.add([failedPage]);
    first.updates.add([
      SourceSearchState(
        source: _source,
        items: const [],
        loading: false,
        hasMore: false,
      ),
    ]);
    expect(controller.state.executedQuery, 'second');
    expect(controller.state.results.single, same(failedPage));
    expect(controller.state.results.single.hasMore, isTrue);
    await controller.loadMore(_source, controller.state.dataset);
    expect(current.pages, 1);
    await controller.close();
    for (final flow in catalog.flows) {
      await flow.updates.close();
    }
  });
}
