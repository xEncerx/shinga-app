part of 'library_test.dart';

// These are headless SQLite/Bloc tests. No widgets are built or pumped.
Future<LibraryState> _until(LibraryBloc bloc, bool Function(LibraryState) predicate) {
  if (predicate(bloc.state)) return Future.value(bloc.state);
  return bloc.stream.firstWhere(predicate).timeout(const Duration(seconds: 10));
}

Future<void> _drain() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

bool _ready(LibraryState state, String id) =>
    state.activeId == id && state.tabs[id] is LibraryTabReady;

Future<void> _nextPage(LibraryBloc bloc, String id) {
  final done = Completer<void>();
  bloc.add(LibraryNextPageRequested(id, done));
  return done.future.timeout(const Duration(seconds: 10));
}

Future<List<String>> _seed(LibraryFixture f, int count, {String? bookmark}) async {
  final ids = <String>[];
  for (var i = 0; i < count; i++) {
    final id = await f.library.add(
      LibraryKey('browser.fixture', '$i'),
      bookmarkId: bookmark ?? BuiltinBookmark.reading.id,
    );
    ids.add(id);
    await (f.database.update(f.database.libraryEntriesTable)..where((t) => t.id.equals(id))).write(
      LibraryEntriesTableCompanion(updatedAt: Value(DateTime.utc(2020).add(Duration(seconds: i)))),
    );
  }
  return ids;
}

// Only the dictionary watch's failure/cancellation boundary is controlled.
// All dictionary delivery/mutations and title reads still use production SQLite.
final class _ControlledBookmarks implements LibraryBookmarks {
  _ControlledBookmarks(this._delegate);

  final LibraryBookmarks _delegate;
  late StreamController<List<LibraryBookmark>> _current;
  Barrier? cancelBarrier;
  int watchCount = 0;
  int activeWatches = 0;
  int cancelledWatches = 0;

  void failCurrent() => _current.addError(StateError('Injected dictionary watch failure'));

  @override
  Stream<List<LibraryBookmark>> watch() {
    late StreamSubscription<List<LibraryBookmark>> native;
    late StreamController<List<LibraryBookmark>> controller;
    controller = StreamController(
      onListen: () {
        watchCount++;
        activeWatches++;
        _current = controller;
        native = _delegate.watch().listen(
          controller.add,
          onError: controller.addError,
          onDone: controller.close,
        );
      },
      onCancel: () async {
        final held = cancelBarrier;
        cancelBarrier = null;
        await native.cancel();
        if (held != null) await held.hold();
        activeWatches--;
        cancelledWatches++;
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  @override
  Future<List<LibraryBookmark>> getAll() => _delegate.getAll();

  @override
  Future<String> create({
    required String name,
    required int argb,
    required BookmarkIcon iconKey,
    required int order,
    PluginCancellationToken? cancellation,
  }) => _delegate.create(
    name: name,
    argb: argb,
    iconKey: iconKey,
    order: order,
    cancellation: cancellation,
  );

  @override
  Future<void> edit(
    String id, {
    required String? name,
    required int argb,
    required BookmarkIcon iconKey,
    PluginCancellationToken? cancellation,
  }) => _delegate.edit(id, name: name, argb: argb, iconKey: iconKey, cancellation: cancellation);

  @override
  Future<void> reorder(List<String> ids, {PluginCancellationToken? cancellation}) =>
      _delegate.reorder(ids, cancellation: cancellation);

  @override
  Future<void> remove(String id, {String? reassignTo, PluginCancellationToken? cancellation}) =>
      _delegate.remove(id, reassignTo: reassignTo, cancellation: cancellation);
}

// The Bloc's read-only repository surface forwards to the real application.
// Fake makes accidental expansion beyond that surface fail loudly in this test.
final class _ReadThroughRepository extends Fake implements LibraryRepository {
  _ReadThroughRepository(this._library);
  final LibraryApplication _library;

  @override
  Future<LibraryPage> readQuery(LibraryQuery query, {required int limit}) =>
      _library.readQuery(query, limit: limit);

  @override
  Stream<void> watchInvalidation() => _library.watchInvalidation();
}

LibraryApplication _withBookmarks(LibraryFixture fixture, LibraryBookmarks bookmarks) =>
    LibraryApplication(
      repository: _ReadThroughRepository(fixture.library),
      sources: fixture.sources,
      bookmarks: bookmarks,
      edits: fixture.library.edits,
      assets: fixture.library.assets,
      disposeLocal: fixture.library.dispose,
    );

void _libraryBrowserTests(LibraryFixture Function() fixture) {
  late LibraryFixture f;
  final reading = BuiltinBookmark.reading.id;
  final planning = BuiltinBookmark.planning.id;
  setUp(() {
    f = fixture();
  });

  test('SQL sentinel boundaries and coherent replacement after unloaded edits', () async {
    final ids = await _seed(f, 81, bookmark: planning);
    for (final count in [0, 39, 40, 41, 80, 81]) {
      await f.database.transaction(() async {
        await f.database
            .update(f.database.libraryEntriesTable)
            .write(LibraryEntriesTableCompanion(bookmarkId: Value(planning)));
        await (f.database.update(f.database.libraryEntriesTable)
              ..where((t) => t.id.isIn(ids.take(count))))
            .write(LibraryEntriesTableCompanion(bookmarkId: Value(reading)));
      });
      for (final limit in [40, 80, 120]) {
        final before = f.trace.titleReads;
        final page = await f.library.readQuery(LibraryQuery(bookmarkId: reading), limit: limit);
        expect(f.trace.titleReads - before, 1);
        expect(page.entries.map((e) => e.id), ids.take(count).toList().reversed.take(limit));
        expect(page.entries, hasLength(min(count, limit)));
        expect(page.hasMore, count > limit);
      }
    }
    await (f.database.update(
      f.database.libraryEntriesTable,
    )..where((t) => t.id.equals(ids.first))).write(
      LibraryEntriesTableCompanion(updatedAt: Value(DateTime.utc(2030))),
    );
    var page = await f.library.readQuery(LibraryQuery(bookmarkId: reading), limit: 80);
    expect(page.entries.first.id, ids.first);
    expect(page.entries.map((e) => e.id).toSet(), hasLength(80));
    await f.library.remove(ids[40]);
    page = await f.library.readQuery(LibraryQuery(bookmarkId: reading), limit: 80);
    expect(page.entries, hasLength(80));
    expect(page.hasMore, isFalse);
    expect(page.entries.any((e) => e.id == ids[40]), isFalse);
    await f.library.edits.bookmark(ids[20], planning);
    final inserted = await f.add(const LibraryKey('browser.fixture', 'external-insert'));
    page = await f.library.readQuery(LibraryQuery(bookmarkId: reading), limit: 80);
    expect(page.entries.map((e) => e.id).toSet(), {
      ...ids.where((id) => id != ids[40] && id != ids[20]),
      inserted,
    });
    expect(page.hasMore, isFalse);
  });

  test('literal Unicode all-locale names respect replacement clear and inheritance', () async {
    final id = await f.add();
    await f.library.edits.metadataPatch(id, {
      LibraryField.title: const LibraryOverride.replace('ЁЖ РУССКОЕ имя'),
      LibraryField.alternativeTitles: const LibraryOverride.replace(['Quoted %_\'"', 'ÄÖÜ alias']),
    });
    expect((await f.library.readQuery(const LibraryQuery(text: 'source title'))).entries, isEmpty);
    for (final text in ['ёж русское', 'РУССКОЕ', '%_\'"', 'äöü']) {
      expect((await f.library.readQuery(LibraryQuery(text: text), limit: 1)).entries.single.id, id);
    }
    expect(
      (await f.library.readQuery(const LibraryQuery(text: '%not-wildcard%'))).entries,
      isEmpty,
    );
    await f.library.edits.metadataPatch(id, {
      LibraryField.alternativeTitles: const LibraryOverride.replace(<String>[]),
    });
    expect((await f.library.readQuery(const LibraryQuery(text: 'äöü'))).entries, isEmpty);
    await f.library.edits.metadataPatch(id, {
      LibraryField.alternativeTitles: const LibraryOverride<List<String>>.clear(),
    });
    expect((await f.library.readQuery(const LibraryQuery(text: 'другое'))).entries, isEmpty);
    await f.library.edits.metadataPatch(id, {
      LibraryField.alternativeTitles: const LibraryOverride<List<String>>.inherit(),
    });
    expect(
      (await f.library.readQuery(const LibraryQuery(text: 'ДРУГОЕ ИМЯ'))).entries.single.id,
      id,
    );
    await f.library.edits.metadataPatch(id, {
      LibraryField.title: const LibraryOverride<String>.inherit(),
    });
    expect((await f.library.readQuery(const LibraryQuery(text: 'русское'))).entries, isEmpty);
  });
  test(
    'inherited localized names sort by requested fallback and search all source locales',
    () async {
      final ids = await _seed(f, 2);
      final titles = [
        {'en': 'Zebra', 'ru': 'Альфа'},
        {'en': 'Apple', 'ru': 'Яблоко'},
      ];
      for (var i = 0; i < ids.length; i++) {
        final entry = (await f.library.get(ids[i]))!;
        final payload = jsonDecode(SnapshotCodec.encode(entry.snapshot)) as Map<String, dynamic>;
        (payload['fields'] as Map<String, dynamic>)['title'] = titles[i];
        await f.database.customStatement('UPDATE library_snapshots SET payload = ? WHERE id = ?', [
          jsonEncode(payload),
          entry.snapshot.id,
        ]);
      }
      expect(
        (await f.library.readQuery(const LibraryQuery(sort: LibraryTitleSort()))).entries
            .map((e) => e.id),
        [ids[1], ids[0]],
      );
      expect(
        (await f.library.readQuery(const LibraryQuery(locale: 'ru', sort: LibraryTitleSort())))
            .entries
            .map((e) => e.id),
        [ids[0], ids[1]],
      );
      expect(
        (await f.library.readQuery(const LibraryQuery(text: 'альфа'))).entries.single.id,
        ids[0],
      );
      await f.library.edits.metadataPatch(ids[0], {
        LibraryField.title: const LibraryOverride.replace('Replacement'),
      });
      expect((await f.library.readQuery(const LibraryQuery(text: 'альфа'))).entries, isEmpty);
    },
  );

  test('all sealed sorts use effective values nulls last and stable UUID ties', () async {
    final ids = await _seed(f, 4);
    final names = ['Zulu', 'берег', 'Alpha', 'Gamma'];
    for (var i = 0; i < ids.length; i++) {
      await f.library.edits.metadataPatch(ids[i], {
        LibraryField.title: LibraryOverride.replace(names[i]),
        LibraryField.publicationStart: i == 3
            ? const LibraryOverride<DateTime>.clear()
            : LibraryOverride.replace(DateTime.utc(i == 0 ? 2010 : 2020)),
      });
      await f.library.edits.rating(ids[i], i == 3 ? null : (i == 0 ? 10 : 2));
    }
    for (final locale in ['ru', 'zh-Hant-TW', 'ja']) {
      for (final direction in LibrarySortDirection.values) {
        final expected = ids.toList()
          ..sort((a, b) {
            String name(String id) => names[ids.indexOf(id)].toLowerCase();
            final order = name(a).compareTo(name(b));
            return order == 0
                ? a.compareTo(b)
                : direction == LibrarySortDirection.ascending
                ? order
                : -order;
          });
        expect(
          (await f.library.readQuery(
            LibraryQuery(locale: locale, sort: LibraryTitleSort(direction)),
          )).entries.map((e) => e.id),
          expected,
        );
      }
    }
    for (final direction in LibrarySortDirection.values) {
      for (final sort in [LibraryYearSort(direction), LibraryRatingSort(direction)]) {
        final page = await f.library.readQuery(LibraryQuery(sort: sort));
        expect(page.entries.last.id, ids.last);
        final tie = [ids[1], ids[2]]..sort();
        final first = sort is LibraryYearSort
            ? (direction == LibrarySortDirection.ascending ? [ids[0], ...tie] : [...tie, ids[0]])
            : (direction == LibrarySortDirection.ascending ? [...tie, ids[0]] : [ids[0], ...tie]);
        expect(page.entries.map((e) => e.id), [...first, ids.last]);
      }
    }
    final sameTime = DateTime.utc(2024);
    await f.database
        .update(f.database.libraryEntriesTable)
        .write(LibraryEntriesTableCompanion(updatedAt: Value(sameTime)));
    for (final direction in LibrarySortDirection.values) {
      expect(
        (await f.library.readQuery(LibraryQuery(sort: LibraryUpdatedSort(direction)))).entries
            .map((e) => e.id),
        ids.toList()..sort(),
      );
    }
  });

  test('one lazy owner reads only selected stale caches without watch fanout', () async {
    await _seed(f, 41);
    final before = f.trace.titleReads;
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    expect(f.trace.titleReads - before, 1);
    expect(bloc.state.tabs.keys, [reading]);
    await _nextPage(bloc, planning);
    expect(f.trace.titleReads - before, 1);
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    expect(f.trace.titleReads - before, 2);
    final planningCache = bloc.state.tabs[planning];
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => s.activeId == reading);
    await _drain();
    expect(f.trace.titleReads - before, 2);
    expect(identical(bloc.state.tabs[planning], planningCache), isTrue);
    bloc
      ..add(const LibrarySortChanged(LibraryUpdatedSort()))
      ..add(const LibrarySearchChanged('  '));
    await _drain();
    expect(f.trace.titleReads - before, 2);
    await f.library.bookmarks.edit(
      reading,
      name: 'New name',
      argb: 0xff00ff00,
      iconKey: BookmarkIcon.clock,
    );
    final ordered = (await f.library.bookmarks.getAll())
        .map((b) => b.id)
        .toList()
        .reversed
        .toList();
    await f.library.bookmarks.reorder(ordered);
    await _until(bloc, (s) => s.bookmarks.first.id == ordered.first);
    expect(bloc.state.activeId, reading);
    expect(f.trace.titleReads - before, 2);
    final dataBefore = f.trace.titleReads;
    final invalidation = f.library.watchInvalidation().first;
    await f.library.edits.note(
      (await f.library.readQuery(LibraryQuery(bookmarkId: reading))).entries.first.id,
      'external',
    );
    await invalidation;
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > 1);
    expect(
      f.trace.titleReads - dataBefore,
      2,
      reason: 'One explicit read above, one active refresh; no hidden fanout.',
    );
    expect(identical(bloc.state.tabs[planning], planningCache), isTrue);
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(
      bloc,
      (s) => _ready(s, planning) && s.tabs[planning]!.dataset > planningCache!.dataset,
    );
    expect(f.trace.titleReads - dataBefore, 3);
  });

  test('debounce latest intent and hidden filter resets retain visible failures', () async {
    await _seed(f, 81);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(80));
    final retained = bloc.state.tabs[reading]!.page;
    f.trace.failRead = true;
    await _nextPage(bloc, reading);
    expect(identical(bloc.state.tabs[reading]!.page, retained), isTrue);
    expect(bloc.state.tabs[reading]!.error, isNotNull);
    final failedReads = f.trace.titleReads;
    await _nextPage(bloc, reading);
    await _nextPage(bloc, reading);
    expect(f.trace.titleReads, failedReads);
    bloc.add(const LibraryRetryRequested());
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.error == null);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(81));
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    final before = f.trace.titleReads;
    bloc
      ..add(const LibrarySearchChanged('discarded'))
      ..add(const LibrarySearchChanged('absent'));
    await _until(bloc, (s) => s.text == 'absent' && _ready(s, planning));
    expect(f.trace.titleReads - before, 1);
    expect(bloc.state.tabs[reading]!.requestedLimit, 120);
    bloc.add(const LibrarySearchChanged('  ABSENT  '));
    await _drain();
    expect(f.trace.titleReads - before, 1);
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.page!.entries.isEmpty);
    expect(bloc.state.tabs[reading]!.requestedLimit, 40);
    expect(f.trace.titleReads - before, 2);
  });

  test('uncancellable A-B-A and data changes reject late real SQL results', () async {
    final ids = await _seed(f, 2);
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await barrier.reached.future;
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => s.activeId == planning);
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => s.activeId == reading);
    final invalidated = f.library.watchInvalidation().first;
    await (f.database.update(
      f.database.libraryEntriesTable,
    )..where((t) => t.id.equals(ids.last))).write(
      LibraryEntriesTableCompanion(bookmarkId: Value(planning)),
    );
    await invalidated;
    await _drain();
    barrier.release.complete();
    await _until(bloc, (s) => _ready(s, reading));
    expect(bloc.state.tabs[reading]!.page!.entries.single.id, ids.first);
    expect(bloc.state.tabs[planning]!.page, isNull);
  });

  test('native hints cover every dependent table without notification-time SELECTs', () async {
    final id = await f.add();
    Future<void> expectHint(Future<void> Function() mutate) async {
      final hint = f.library.watchInvalidation().first.timeout(const Duration(seconds: 10));
      final before = f.trace.selects.length;
      await mutate();
      await hint;
      await _drain();
      expect(f.trace.selects.length, before, reason: 'Notifications do not execute SELECT.');
    }

    await expectHint(() async {
      await (f.database.update(f.database.libraryEntriesTable)..where((t) => t.id.equals(id)))
          .write(LibraryEntriesTableCompanion(updatedAt: Value(DateTime.utc(2030))));
    });
    await expectHint(() async {
      await (f.database.update(f.database.libraryUserStateTable)
            ..where((t) => t.entryId.equals(id)))
          .write(const LibraryUserStateTableCompanion(note: Value('direct')));
    });
    await expectHint(() async {
      await f.database
          .update(f.database.librarySnapshotsTable)
          .write(LibrarySnapshotsTableCompanion(fetchedAt: Value(DateTime.utc(2025))));
    });
    await expectHint(() async {
      await f.database
          .into(f.database.libraryOverridesTable)
          .insert(
            LibraryOverridesTableCompanion.insert(
              entryId: id,
              field: 'alternativeTitles',
              value: '["external"]',
            ),
          );
    });
    var dictionarySignalled = false;
    final sub = f.library.watchInvalidation().listen((_) => dictionarySignalled = true);
    addTearDown(sub.cancel);
    final beforeRollback = f.trace.selects.length;
    await expectLater(
      f.database.transaction(() async {
        await (f.database.update(f.database.libraryUserStateTable)
              ..where((t) => t.entryId.equals(id)))
            .write(const LibraryUserStateTableCompanion(note: Value('rolled back')));
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    await _drain();
    expect(
      f.trace.selects.length,
      beforeRollback,
      reason: 'Rollback hints must also be SELECT-free.',
    );
    dictionarySignalled = false;
    await f.library.bookmarks.edit(
      reading,
      name: 'dictionary only',
      argb: 1,
      iconKey: BookmarkIcon.book,
    );
    await _drain();
    expect(dictionarySignalled, isFalse);
  });

  test(
    'rollback hints expose no phantom data and later commits refresh only active caches',
    () async {
      final id = await f.add();
      final hiddenId = await f.library.add(
        const LibraryKey('browser.fixture', 'hidden'),
        bookmarkId: planning,
      );
      final original = (await f.library.get(id))!;
      final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
      addTearDown(bloc.close);
      await _until(bloc, (s) => _ready(s, reading));
      bloc.add(LibraryBookmarkSelected(planning));
      await _until(bloc, (s) => _ready(s, planning));
      final hiddenCache = bloc.state.tabs[planning];
      bloc.add(LibraryBookmarkSelected(reading));
      await _until(bloc, (s) => _ready(s, reading));
      final observed = <LibraryState>[];
      final subscription = bloc.stream.listen(observed.add);
      addTearDown(subscription.cancel);
      final before = f.trace.titleReadArguments.length;

      await expectLater(
        f.database.transaction(() async {
          await (f.database.update(f.database.libraryEntriesTable)..where((t) => t.id.equals(id)))
              .write(LibraryEntriesTableCompanion(bookmarkId: Value(planning)));
          await (f.database.update(f.database.libraryUserStateTable)
                ..where((t) => t.entryId.equals(id)))
              .write(const LibraryUserStateTableCompanion(note: Value('phantom rollback')));
          await f.database
              .into(f.database.libraryOverridesTable)
              .insert(
                LibraryOverridesTableCompanion.insert(
                  entryId: id,
                  field: 'title',
                  value: '"Phantom rollback"',
                ),
              );
          throw StateError('rollback');
        }),
        throwsStateError,
      );
      // Flush native delivery and the SQL queue whether rollback emits a hint or not.
      await _drain();
      await f.database.customSelect('SELECT 1').get();
      await _drain();
      await _until(bloc, (s) => _ready(s, reading));
      final settledRollbackReads = f.trace.titleReads;
      await f.database.customSelect('SELECT 1').get();
      await _drain();
      expect(
        f.trace.titleReads,
        settledRollbackReads,
        reason: 'Refresh must settle, not self-invalidate.',
      );
      expect(bloc.state.tabs[reading]!.page!.entries.single.id, id);
      expect(identical(bloc.state.tabs[planning], hiddenCache), isTrue);
      for (final state in [bloc.state, ...observed]) {
        expect(state.tabs[reading]!.page!.entries.map((e) => e.id), [id]);
        expect(state.tabs[planning]!.page!.entries.map((e) => e.id), [hiddenId]);
        for (final entry in state.tabs.values.expand(
          (tab) => tab.page?.entries ?? <LibraryEntry>[],
        )) {
          expect(entry.userState.note, isNot('phantom rollback'));
          expect(
            entry.metadata.value(LibraryField.title, FixtureSources.locale),
            isNot('Phantom rollback'),
          );
        }
      }
      final persisted = (await f.library.get(id))!;
      expect(persisted.userState.bookmarkId, reading);
      expect(persisted.userState.note, original.userState.note);
      expect(
        persisted.metadata.value(LibraryField.title, FixtureSources.locale),
        original.metadata.value(LibraryField.title, FixtureSources.locale),
      );

      await f.database.transaction(() async {
        await (f.database.update(f.database.libraryEntriesTable)..where((t) => t.id.equals(id)))
            .write(LibraryEntriesTableCompanion(bookmarkId: Value(planning)));
        await (f.database.update(f.database.libraryUserStateTable)
              ..where((t) => t.entryId.equals(id)))
            .write(const LibraryUserStateTableCompanion(note: Value('later committed')));
      });
      await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.page!.entries.isEmpty);
      final settledCommitReads = f.trace.titleReads;
      await f.database.customSelect('SELECT 1').get();
      await _drain();
      expect(f.trace.titleReads, settledCommitReads, reason: 'A real commit must also settle.');
      expect(identical(bloc.state.tabs[planning], hiddenCache), isTrue);
      expect(
        f.trace.titleReadArguments.skip(before).every((args) => args.contains(reading)),
        isTrue,
        reason: 'Neither visited nor unvisited hidden bookmarks may issue background title reads.',
      );
      bloc.add(LibraryBookmarkSelected(planning));
      await _until(
        bloc,
        (s) => _ready(s, planning) && s.tabs[planning]!.page!.entries.any((e) => e.id == id),
      );
      final moved = bloc.state.tabs[planning]!.page!.entries.singleWhere((e) => e.id == id);
      expect(moved.userState.note, 'later committed');
      expect(
        moved.metadata.value(LibraryField.title, FixtureSources.locale),
        original.metadata.value(LibraryField.title, FixtureSources.locale),
      );
      expect(bloc.state.tabs[planning]!.page!.entries.map((e) => e.id).toSet(), {id, hiddenId});
      expect(
        f.trace.titleReads,
        settledCommitReads + 1,
        reason: 'Dirty hidden cache reads only on entry.',
      );
      bloc.add(LibraryBookmarkSelected(reading));
      await _until(bloc, (s) => _ready(s, reading));
      await _drain();
      expect(
        f.trace.titleReads,
        settledCommitReads + 1,
        reason: 'Fresh cache reentry must not query.',
      );
    },
  );

  test('atomic edit reorder and delete rollback keep dictionary and memberships', () async {
    final custom = await f.library.bookmarks.create(
      name: 'custom',
      argb: 12,
      iconKey: BookmarkIcon.clock,
      order: 9,
    );
    final id = await f.library.add(const LibraryKey('bookmarks', 'one'), bookmarkId: custom);
    final before = await f.library.bookmarks.getAll();
    f.trace.failOn = SqlBoundary.removeBookmark;
    await expectLater(f.library.bookmarks.remove(custom, reassignTo: reading), throwsStateError);
    expect((await f.library.get(id))!.userState.bookmarkId, custom);
    expect((await f.library.bookmarks.getAll()).map((b) => b.id), before.map((b) => b.id));
    await expectLater(f.library.bookmarks.reorder([reading, reading]), throwsArgumentError);
    expect((await f.library.bookmarks.getAll()).map((b) => b.id), before.map((b) => b.id));
    f.trace.failOn = SqlBoundary.dictionaryPublication;
    await expectLater(
      f.library.bookmarks.edit(custom, name: 'not published', argb: 88, iconKey: BookmarkIcon.book),
      throwsStateError,
    );
    final rolledBack = (await f.library.bookmarks.getAll()).singleWhere((b) => b.id == custom);
    expect(
      (rolledBack.nameOverride, rolledBack.argb, rolledBack.iconKey),
      ('custom', 12, BookmarkIcon.clock),
    );
    f.trace.failOn = SqlBoundary.dictionaryPublication;
    await expectLater(
      f.library.bookmarks.reorder(before.map((b) => b.id).toList().reversed.toList()),
      throwsStateError,
    );
    expect(
      (await f.library.bookmarks.getAll()).map((b) => (b.id, b.order, b.revision)),
      before.map((b) => (b.id, b.order, b.revision)),
    );
    final seen = <List<LibraryBookmark>>[];
    final sub = f.library.bookmarks.watch().listen(seen.add);
    addTearDown(sub.cancel);
    await _drain();
    await f.library.bookmarks.edit(custom, name: 'complete', argb: 99, iconKey: BookmarkIcon.check);
    await _drain();
    for (final values in seen) {
      final value = values.singleWhere((b) => b.id == custom);
      expect((
        value.nameOverride,
        value.argb,
        value.iconKey,
      ), anyOf(('custom', 12, BookmarkIcon.clock), ('complete', 99, BookmarkIcon.check)));
    }
    final order = before.map((b) => b.id).toList().reversed.toList();
    await f.library.bookmarks.reorder(order);
    expect((await f.library.bookmarks.getAll()).map((b) => b.id), order);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => s.bookmarks.isNotEmpty);
    bloc.add(LibraryBookmarkSelected(custom));
    await _until(bloc, (s) => _ready(s, custom));
    final index = bloc.state.bookmarks.indexWhere((b) => b.id == custom);
    final remaining = bloc.state.bookmarks.where((b) => b.id != custom).toList();
    final fallback = remaining[index.clamp(0, remaining.length - 1)].id;
    await f.library.bookmarks.remove(custom, reassignTo: reading);
    await _until(bloc, (s) => s.activeId == fallback && !s.tabs.containsKey(custom));
    expect((await f.library.get(id))!.userState.bookmarkId, reading);
  });

  test('external add move remove commits refresh one loaded prefix without hidden reads', () async {
    await _seed(f, 81);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    final initial = bloc.state.tabs[reading]!.dataset;
    final before = f.trace.titleReads;
    final id = await f.library.add(const LibraryKey('external', 'new'), bookmarkId: planning);
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > initial);
    expect(f.trace.titleReads - before, 1);
    expect(bloc.state.tabs.keys, [reading]);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(80));
    var dataset = bloc.state.tabs[reading]!.dataset;
    await f.library.edits.bookmark(id, reading);
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > dataset);
    expect(f.trace.titleReads - before, 2);
    expect(bloc.state.tabs[reading]!.page!.entries.first.id, id);
    expect(bloc.state.tabs[reading]!.page!.entries.map((e) => e.id).toSet(), hasLength(80));
    dataset = bloc.state.tabs[reading]!.dataset;
    await f.library.remove(id);
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > dataset);
    expect(f.trace.titleReads - before, 3);
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
    expect(bloc.state.tabs[reading]!.page!.entries.any((e) => e.id == id), isFalse);
    expect(bloc.state.tabs[reading]!.page!.hasMore, isTrue);
    dataset = bloc.state.tabs[reading]!.dataset;
    final first = bloc.state.tabs[reading]!.page!.entries.first;
    await f.database.transaction(() async {
      await (f.database.update(
        f.database.libraryUserStateTable,
      )..where((t) => t.entryId.equals(first.id))).write(
        const LibraryUserStateTableCompanion(
          note: Value('direct, unchanged aggregate revision'),
          rating: Value(10),
        ),
      );
      await f.database
          .into(f.database.libraryOverridesTable)
          .insertOnConflictUpdate(
            LibraryOverridesTableCompanion.insert(
              entryId: first.id,
              field: 'title',
              value: '"Прямое изменение"',
            ),
          );
    });
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > dataset);
    final changed = bloc.state.tabs[reading]!.page!.entries.singleWhere((e) => e.id == first.id);
    expect(changed.revision, first.revision);
    expect(changed.userState.rating, 10);
    expect(
      changed.metadata.value(LibraryField.title, LocaleTag.tryParse('ru')!),
      'Прямое изменение',
    );
    expect(f.trace.titleReads - before, 4);
  });

  test('filter locale and deletion supersede uncancellable expansion and selection', () async {
    await _seed(f, 81);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final expansion = _nextPage(bloc, reading);
    await barrier.reached.future;
    bloc
      ..add(const LibraryLocaleChanged('ru'))
      ..add(const LibrarySearchChanged('absent'));
    await _until(bloc, (s) => s.text == 'absent' && s.locale == 'ru');
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    barrier.release.complete();
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.page!.entries.isEmpty);
    expect(bloc.state.tabs[reading]!.requestedLimit, 40);
    final custom = await f.library.bookmarks.create(
      name: 'temporary',
      argb: 12,
      iconKey: BookmarkIcon.book,
      order: 99,
    );
    await _until(bloc, (s) => s.bookmarks.any((b) => b.id == custom));
    final deletion = Barrier();
    f.trace.readBarrier = deletion;
    bloc.add(LibraryBookmarkSelected(custom));
    await deletion.reached.future;
    await (f.database.delete(
      f.database.libraryBookmarksTable,
    )..where((t) => t.id.equals(custom))).go();
    await _until(bloc, (s) => s.activeId != custom && !s.tabs.containsKey(custom));
    deletion.release.complete();
    await _until(bloc, (s) => s.activeId != null && _ready(s, s.activeId!));
    expect(bloc.state.tabs.containsKey(custom), isFalse);
  });

  test('commits refresh the loaded size and new hidden filters release failure gating', () async {
    final ids = await _seed(f, 81);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    f.trace.failRead = true;
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.requestedLimit, 120);
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
    final dataset = bloc.state.tabs[reading]!.dataset;
    await f.library.edits.note(ids.last, 'external commit after failed expansion');
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > dataset);
    expect(bloc.state.tabs[reading]!.requestedLimit, 80);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(80));
    f.trace.failRead = true;
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.error, isNotNull);
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    bloc.add(const LibrarySearchChanged('absent'));
    await _until(bloc, (s) => _ready(s, planning) && s.text == 'absent');
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.page!.entries.isEmpty);
    expect(bloc.state.tabs[reading]!.error, isNull);
    expect(bloc.state.tabs[reading]!.requestedLimit, 40);
  });

  test('failed initial read is not empty and close discards late completion', () async {
    f.trace.failRead = true;
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    await _until(bloc, (s) => s.tabs[reading]?.error != null);
    expect(bloc.state.tabs[reading]!.page, isNull);
    final reads = f.trace.titleReads;
    await _nextPage(bloc, reading);
    expect(f.trace.titleReads, reads);
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    bloc.add(const LibraryRetryRequested());
    await barrier.reached.future;
    await bloc.close();
    barrier.release.complete();
    await _drain();
    expect(bloc.state.tabs[reading]!.page, isNull);
  });
  test('startup is explicit and equivalent debounced intent never reads', () async {
    final bloc = LibraryBloc(f.library);
    addTearDown(bloc.close);
    await _drain();
    expect(bloc.state.bookmarksStatus, LibraryBookmarksStatus.initial);
    expect(bloc.state.tabs, isEmpty);
    final before = f.trace.titleReads;
    bloc
      ..add(const LibraryStarted())
      ..add(const LibraryStarted());
    await _until(bloc, (s) => _ready(s, reading));
    expect(f.trace.titleReads, before + 1);
    final observed = <LibraryState>[];
    final subscription = bloc.stream.listen(observed.add);
    addTearDown(subscription.cancel);

    bloc.add(const LibrarySearchChanged('must-not-apply'));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(bloc.state.text, isEmpty);
    bloc.add(const LibrarySearchChanged('  '));
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(bloc.state.text, isEmpty);
    expect(
      f.trace.titleReads,
      before + 1,
      reason: 'Reverting pending input to applied text cancels the pending edit.',
    );

    bloc
      ..add(const LibrarySearchChanged('  ABSENT  '))
      ..add(const LibrarySortChanged(LibraryTitleSort()));
    await _until(bloc, (s) => _ready(s, reading) && s.sort is LibraryTitleSort);
    expect(bloc.state.text, isEmpty);
    await _until(bloc, (s) => _ready(s, reading) && s.text == 'absent');
    final settled = f.trace.titleReads;
    bloc
      ..add(const LibrarySearchChanged(' absent '))
      ..add(const LibrarySortChanged(LibraryTitleSort()))
      ..add(const LibraryLocaleChanged('en'))
      ..add(LibraryBookmarkSelected(reading));
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(f.trace.titleReads, settled);
    for (final state in observed) {
      final active = state.activeId;
      final tab = state.tabs[active];
      if (active != null && tab is LibraryTabReady) {
        expect(
          tab.isCurrent(state.queryFor(active), state.dataRevision),
          isTrue,
          reason: 'Applied intent and its loading transition must publish atomically.',
        );
      }
    }
  });

  test('paging acknowledges terminal success failure and every rejection', () async {
    await _seed(f, 81);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    for (final id in [planning, 'unknown']) {
      await _nextPage(bloc, id);
    }
    final initial = bloc.state.tabs[reading]!.data;
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final done = Completer<void>();
    bloc.add(LibraryNextPageRequested(reading, done));
    await barrier.reached.future;
    expect(done.isCompleted, isFalse);
    expect(bloc.state.tabs[reading], isA<LibraryTabLoading>());
    expect(identical(bloc.state.tabs[reading]!.data, initial), isTrue);
    await _nextPage(bloc, reading);
    expect(done.isCompleted, isFalse, reason: 'A duplicate cannot acknowledge the admitted read.');
    LibraryTabState? terminal;
    final acknowledgement = done.future.then((_) => terminal = bloc.state.tabs[reading]);
    barrier.release.complete();
    await acknowledgement;
    expect(terminal, isA<LibraryTabReady>());
    expect(terminal!.loadedLimit, 80);
    expect(terminal!.page!.entries, hasLength(80));

    final retained = terminal!.data;
    f.trace.failRead = true;
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading], isA<LibraryTabFailure>());
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
    expect(bloc.state.tabs[reading]!.requestedLimit, 120);
    final reads = f.trace.titleReads;
    await _nextPage(bloc, reading);
    expect(f.trace.titleReads, reads);
    bloc.add(const LibraryRetryRequested());
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.loadedLimit == 120);
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.page!.hasMore, isFalse);
  });

  test('cached selection cancels paging before held SQL ends without another read', () async {
    await _seed(f, 41);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    final cached = bloc.state.tabs[planning];
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => _ready(s, reading));
    final retained = bloc.state.tabs[reading]!.data;
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final expansion = _nextPage(bloc, reading);
    await barrier.reached.future;
    final reads = f.trace.titleReads;
    bloc.add(LibraryBookmarkSelected(planning));
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    expect(bloc.state.activeId, planning);
    expect(identical(bloc.state.tabs[planning], cached), isTrue);
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
    expect(bloc.state.tabs[reading]!.requestedLimit, 40);
    expect(f.trace.titleReads, reads);
    barrier.release.complete();
    await f.database.customSelect('SELECT 1').get();
    await _drain();
    expect(identical(bloc.state.tabs[planning], cached), isTrue);
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
  });

  test('native invalidation cancels paging before held SQL and refreshes loaded size', () async {
    final ids = await _seed(f, 81);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final expansion = _nextPage(bloc, reading);
    await barrier.reached.future;
    await (f.database.update(
      f.database.libraryUserStateTable,
    )..where((table) => table.entryId.equals(ids.last))).write(
      const LibraryUserStateTableCompanion(note: Value('external invalidation')),
    );
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    expect(bloc.state.tabs[reading]!.requestedLimit, 80);
    barrier.release.complete();
    await _until(
      bloc,
      (s) =>
          _ready(s, reading) &&
          s.tabs[reading]!.page!.entries.any(
            (entry) => entry.userState.note == 'external invalidation',
          ),
    );
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
  });

  test('deleted paging tab settles while SQL is held and cannot restore its cache', () async {
    final custom = await f.library.bookmarks.create(
      name: 'temporary paging',
      argb: 12,
      iconKey: BookmarkIcon.book,
      order: 99,
    );
    await _seed(f, 41, bookmark: custom);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => s.bookmarksStatus == LibraryBookmarksStatus.ready);
    bloc.add(LibraryBookmarkSelected(custom));
    await _until(bloc, (s) => _ready(s, custom));
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final expansion = _nextPage(bloc, custom);
    await barrier.reached.future;
    await f.database.transaction(() async {
      await (f.database.update(
        f.database.libraryEntriesTable,
      )..where((table) => table.bookmarkId.equals(custom))).write(
        LibraryEntriesTableCompanion(bookmarkId: Value(reading)),
      );
      await (f.database.delete(
        f.database.libraryBookmarksTable,
      )..where((table) => table.id.equals(custom))).go();
    });
    await _until(bloc, (s) => s.activeId != custom && !s.tabs.containsKey(custom));
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    barrier.release.complete();
    await _until(bloc, (s) => s.activeId != null && _ready(s, s.activeId!));
    expect(bloc.state.tabs.containsKey(custom), isFalse);
  });

  test('close acknowledges active and queued pagers before held SQL ends', () async {
    await _seed(f, 41);
    final bloc = LibraryBloc(f.library)..add(const LibraryStarted());
    await _until(bloc, (s) => _ready(s, reading));
    final retained = bloc.state.tabs[reading]!.data;
    final barrier = Barrier();
    f.trace.readBarrier = barrier;
    final active = _nextPage(bloc, reading);
    await barrier.reached.future;
    final queued = _nextPage(bloc, reading);
    await bloc.close().timeout(const Duration(seconds: 10));
    await Future.wait([active, queued]);
    expect(barrier.release.isCompleted, isFalse);
    await _nextPage(bloc, reading);
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
    barrier.release.complete();
    await f.database.customSelect('SELECT 1').get();
    await _drain();
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);

    final immediate = LibraryBloc(f.library)..add(const LibraryStarted());
    final pending = _nextPage(immediate, reading);
    await immediate.close();
    await pending;
  });

  test('overlapping dictionary retries own one replacement without title retries', () async {
    await f.add();
    final bookmarks = _ControlledBookmarks(f.library.bookmarks);
    final application = _withBookmarks(f, bookmarks);
    addTearDown(application.dispose);
    final bloc = LibraryBloc(application)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    final retained = bloc.state.tabs[reading];
    final reads = f.trace.titleReads;
    expect(bookmarks.activeWatches, 1);
    bookmarks.failCurrent();
    await _until(bloc, (s) => s.bookmarksStatus == LibraryBookmarksStatus.failure);
    final cancellation = Barrier();
    addTearDown(() {
      if (!cancellation.release.isCompleted) cancellation.release.complete();
    });
    bookmarks.cancelBarrier = cancellation;
    bloc
      ..add(const LibraryRetryRequested())
      ..add(const LibraryRetryRequested());
    await cancellation.reached.future.timeout(const Duration(seconds: 10));
    expect(bloc.state.bookmarksStatus, LibraryBookmarksStatus.recovering);
    expect(bookmarks.watchCount, 1);
    expect(f.trace.titleReads, reads);
    await f.library.bookmarks.edit(
      reading,
      name: 'Recovery delivery',
      argb: 12,
      iconKey: BookmarkIcon.book,
    );
    cancellation.release.complete();
    await _until(
      bloc,
      (s) =>
          s.bookmarksStatus == LibraryBookmarksStatus.ready &&
          s.bookmarks.any((bookmark) => bookmark.nameOverride == 'Recovery delivery'),
    );
    await _drain();
    expect(bookmarks.watchCount, 2);
    expect(bookmarks.activeWatches, 1);
    expect(bookmarks.cancelledWatches, 1);
    expect(identical(bloc.state.tabs[reading], retained), isTrue);
    expect(
      f.trace.titleReads,
      reads,
      reason: 'A retry during dictionary recovery must not fall through to title retry.',
    );
    await bloc.close();
    expect(bookmarks.activeWatches, 0);
    expect(bookmarks.cancelledWatches, 2);
  });

  test('close during held dictionary recovery admits no replacement watch', () async {
    final bookmarks = _ControlledBookmarks(f.library.bookmarks);
    final application = _withBookmarks(f, bookmarks);
    addTearDown(application.dispose);
    final bloc = LibraryBloc(application)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    bookmarks.failCurrent();
    await _until(bloc, (s) => s.bookmarksStatus == LibraryBookmarksStatus.failure);
    final cancellation = Barrier();
    addTearDown(() {
      if (!cancellation.release.isCompleted) cancellation.release.complete();
    });
    bookmarks.cancelBarrier = cancellation;
    bloc
      ..add(const LibraryRetryRequested())
      ..add(const LibraryRetryRequested());
    await cancellation.reached.future.timeout(const Duration(seconds: 10));
    final closing = bloc.close();
    await _drain();
    expect(bookmarks.watchCount, 1);
    cancellation.release.complete();
    await closing.timeout(const Duration(seconds: 10));
    expect(bookmarks.watchCount, 1);
    expect(bookmarks.activeWatches, 0);
    expect(bookmarks.cancelledWatches, 1);
  });
}
