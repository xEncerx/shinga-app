import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/features/search/data/search_history_repository_impl.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';

void main() {
  const global = SearchScope.global();
  const alpha = SearchScope.source('alpha');
  const beta = SearchScope.source('beta');
  late AppDatabase database;
  late SearchHistoryRepository history;
  final tiedTime = DateTime.utc(2026, 11, 2);

  group('scoped history', () {
    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      history = SearchHistoryRepositoryImpl(database.searchHistoryDao, now: () => tiedTime);
    });
    tearDown(() => database.close());

    Future<List<String>> queries(SearchScope scope) async =>
        (await history.watch(scope).first).map((entry) => entry.query).toList();

    test('exact recurrence promotes newest under timestamp ties without case folding', () async {
      await history.record(global, 'Manga');
      await history.record(global, 'manga');
      await history.record(global, 'Manga ');
      await history.record(global, 'Manga');
      expect(await queries(global), ['Manga', 'Manga ', 'manga']);
      final rows = await history.watch(global).first;
      expect(rows.map((row) => row.usedAt), everyElement(tiedTime));
    });

    test('retains fifty per logical scope and promotion survives pruning', () async {
      for (var i = 0; i < 55; i++) {
        await history.record(global, 'g$i');
        await history.record(alpha, 'a$i');
      }
      await history.record(beta, 'b');
      expect(await queries(global), List.generate(50, (i) => 'g${54 - i}'));
      expect(await queries(alpha), List.generate(50, (i) => 'a${54 - i}'));
      await history.record(alpha, 'a5');
      await history.record(alpha, 'a55');
      final kept = await queries(alpha);
      expect(kept.length, 50);
      expect(kept.take(2), ['a55', 'a5']);
      expect(kept, isNot(contains('a6')));
      expect(await queries(beta), ['b']);
      // A replacement installation resolves to the same logical plugin history.
      expect(await queries(const SearchScope.source('alpha')), kept);
      expect((await queries(global)).first, 'g54');
    });

    test('delete and clear affect only active scope and exact spelling', () async {
      for (final scope in [global, alpha, beta]) {
        await history.record(scope, 'Query');
        await history.record(scope, 'query');
      }
      await history.delete(alpha, 'Query');
      expect(await queries(alpha), ['query']);
      expect(await queries(global), ['query', 'Query']);
      await history.clear(alpha);
      expect(await queries(alpha), isEmpty);
      expect(await queries(beta), ['query', 'Query']);
      await history.delete(global, 'absent');
      expect(await queries(global), ['query', 'Query']);
    });

    test('a plugin named global cannot collide with global history', () async {
      const namedGlobal = SearchScope.source('global');
      await history.record(global, 'application query');
      await history.record(namedGlobal, 'source query');
      expect(await queries(global), ['application query']);
      expect(await queries(namedGlobal), ['source query']);
      await history.clear(namedGlobal);
      expect(await queries(global), ['application query']);
    });

    test('blank queries do not create entries or consume scope capacity', () async {
      await Future.wait(['', ' ', '\n\t', '   \r\n'].map((query) => history.record(alpha, query)));
      expect(await queries(alpha), isEmpty);
      await history.record(alpha, '0');
      expect(await queries(alpha), ['0']);
    });

    test('concurrent promotions and pruning publish only committed invariants', () async {
      final snapshots = <List<SearchHistoryEntry>>[];
      final subscription = history.watch(alpha).listen(snapshots.add);
      await Future.wait([
        for (var i = 0; i < 80; i++) history.record(alpha, 'q$i'),
        for (var i = 0; i < 15; i++) history.record(global, 'g$i'),
      ]);
      await Future.wait(List.generate(20, (_) => history.record(alpha, 'same')));
      final result = await history.watch(alpha).first;
      expect(result.length, 50);
      expect(result.first.query, 'same');
      expect(result.where((entry) => entry.query == 'same').length, 1);
      expect(await queries(global), List.generate(15, (i) => 'g${14 - i}'));
      await subscription.cancel();
      expect(snapshots, isNotEmpty);
      for (final snapshot in snapshots) {
        expect(snapshot.length, lessThanOrEqualTo(50));
        expect(snapshot.map((entry) => entry.query).toSet().length, snapshot.length);
      }
    });
  });

  test('durable reopen preserves exact queries ordering and scope isolation', () async {
    final directory = await Directory.systemTemp.createTemp('shinga-search-history-');
    final file = File('${directory.path}/history.sqlite');
    var durable = AppDatabase(NativeDatabase(file));
    try {
      var repository = SearchHistoryRepositoryImpl(durable.searchHistoryDao, now: () => tiedTime);
      await repository.record(global, 'global');
      await repository.record(alpha, 'one');
      await repository.record(alpha, 'two');
      await repository.record(alpha, 'one');
      await durable.close();
      durable = AppDatabase(NativeDatabase(file));
      repository = SearchHistoryRepositoryImpl(durable.searchHistoryDao, now: () => tiedTime);
      expect((await repository.watch(alpha).first).map((entry) => entry.query), ['one', 'two']);
      expect((await repository.watch(global).first).single.query, 'global');
      await repository.clear(alpha);
      expect(await repository.watch(alpha).first, isEmpty);
      expect((await repository.watch(global).first).single.query, 'global');
    } finally {
      await durable.close();
      await directory.delete(recursive: true);
    }
  });
}
