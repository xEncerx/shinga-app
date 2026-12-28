import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/browser/state/state.dart';

/// Acknowledged deterministic admission barrier, never a timing-based race.
final class Barrier {
  /// Completes when production work reaches the controlled boundary.
  final reached = Completer<void>();

  /// Releases the admitted operation.
  final release = Completer<void>();

  /// Acknowledges and blocks until explicitly released.
  Future<void> hold() async {
    reached.complete();
    await release.future;
  }
}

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

final String reading = BuiltinBookmark.reading.id.value;
final String planning = BuiltinBookmark.planning.id.value;
LibraryBookmark _bookmark(String id, String name) => LibraryBookmark(
  id: id,
  builtinKey: null,
  nameOverride: name,
  argb: 1,
  iconKey: BookmarkIcon.book,
);

final class _Pages {
  final changes = StreamController<void>.broadcast();
  final records = <LibraryCard>[];
  final labels = StreamController<void>.broadcast();
  final List<LibraryBookmark> dictionary = [
    _bookmark(reading, 'Reading'),
    _bookmark(planning, 'Planning'),
  ];
  Barrier? readBarrier;
  bool failRead = false;
  int titleReads = 0;
  String selected = reading;
  void seed(int count) {
    for (var i = 0; i < count; i++) {
      records.add(LibraryCard('item-$i', 'Book $i', null));
    }
  }

  Future<LibraryPage> read(LibraryQuery query, {required int limit}) async {
    titleReads++;
    final barrier = readBarrier;
    readBarrier = null;
    if (failRead) {
      failRead = false;
      throw WriteFailure.busy;
    }
    final result = query.text == 'absent' || query.bookmarkId == planning
        ? <LibraryCard>[]
        : records;
    final page = LibraryPage(result.take(limit).toList(), hasMore: result.length > limit);
    await barrier?.hold();
    return page;
  }

  Stream<BookmarkDirectory> directory() => Stream.multi((events) {
    BookmarkDirectory snapshot() => (bookmarks: List.unmodifiable(dictionary), selected: selected);
    events.add(snapshot());
    final updates = labels.stream.listen((_) => events.add(snapshot()));
    events.onCancel = updates.cancel;
  });

  LibraryBloc open([_ControlledBookmarks? control]) => LibraryBloc(
    read: read,
    changes: () => changes.stream,
    directory: control?.watch ?? directory,
  );
  Future<void> close() async {
    await changes.close();
    await labels.close();
  }
}

final class _ControlledBookmarks {
  _ControlledBookmarks(this._delegate);

  final _Pages _delegate;
  late StreamController<BookmarkDirectory> _current;
  Barrier? cancelBarrier;
  int watchCount = 0;
  int activeWatches = 0;
  int cancelledWatches = 0;

  void failCurrent() => _current.addError(StateError('Injected dictionary watch failure'));

  Stream<BookmarkDirectory> watch() {
    late StreamSubscription<BookmarkDirectory> native;
    late StreamController<BookmarkDirectory> controller;
    controller = StreamController(
      onListen: () {
        watchCount++;
        activeWatches++;
        _current = controller;
        native = _delegate.directory().listen(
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
}

void main() {
  late _Pages f;
  setUp(() {
    f = _Pages();
    addTearDown(f.close);
  });
  test('the default selects the first query but never redirects an open tab', () async {
    f.selected = planning;
    final control = _ControlledBookmarks(f);
    final bloc = f.open(control)..add(const LibraryStarted());
    addTearDown(bloc.close);
    final initial = await _until(bloc, (s) => _ready(s, planning));
    expect(initial.tabs.keys, [planning]);
    expect(initial.tabs[planning]!.loadedLimit, 40);
    f.selected = reading;
    f.labels.add(null);
    await _drain();
    expect(bloc.state.activeId, planning);
    control.failCurrent();
    await _until(bloc, (s) => s.bookmarksStatus == LibraryBookmarksStatus.failure);
    bloc.add(const LibraryRetryRequested());
    await _until(bloc, (s) => s.bookmarksStatus == LibraryBookmarksStatus.ready);
    expect(bloc.state.activeId, planning);
    expect(f.titleReads, 1);
  });

  test('one lazy owner reads only selected stale caches without watch fanout', () async {
    f.seed(41);
    final before = f.titleReads;
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    expect(f.titleReads - before, 1);
    expect(bloc.state.tabs.keys, [reading]);
    await _nextPage(bloc, planning);
    expect(f.titleReads - before, 1);
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    expect(f.titleReads - before, 2);
    final planningCache = bloc.state.tabs[planning];
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => s.activeId == reading);
    await _drain();
    expect(f.titleReads - before, 2);
    expect(identical(bloc.state.tabs[planning], planningCache), isTrue);
    bloc
      ..add(const LibrarySortChanged(LibraryUpdatedSort()))
      ..add(const LibrarySearchChanged('  '));
    await _drain();
    expect(f.titleReads - before, 2);
    f.dictionary[0] = _bookmark(reading, 'New name');
    f.dictionary.insert(0, f.dictionary.removeLast());
    f.labels.add(null);
    final ordered = f.dictionary.map((b) => b.id).toList();
    await _until(bloc, (s) => s.bookmarks.first.id == ordered.first);
    expect(bloc.state.activeId, reading);
    expect(f.titleReads - before, 2);
    final dataBefore = f.titleReads;
    await f.read(LibraryQuery(bookmarkId: reading), limit: 40);
    f.changes.add(null);
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > 1);
    expect(
      f.titleReads - dataBefore,
      2,
      reason: 'One explicit read above, one active refresh; no hidden fanout.',
    );
    expect(identical(bloc.state.tabs[planning], planningCache), isTrue);
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(
      bloc,
      (s) => _ready(s, planning) && s.tabs[planning]!.dataset > planningCache!.dataset,
    );
    expect(f.titleReads - dataBefore, 3);
  });

  test('debounce latest intent and hidden filter resets retain visible failures', () async {
    f.seed(81);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(80));
    final retained = bloc.state.tabs[reading]!.page;
    f.failRead = true;
    await _nextPage(bloc, reading);
    expect(identical(bloc.state.tabs[reading]!.page, retained), isTrue);
    expect(bloc.state.tabs[reading]!.error, isNotNull);
    final failedReads = f.titleReads;
    await _nextPage(bloc, reading);
    await _nextPage(bloc, reading);
    expect(f.titleReads, failedReads);
    bloc.add(const LibraryRetryRequested());
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.error == null);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(81));
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    final before = f.titleReads;
    bloc
      ..add(const LibrarySearchChanged('discarded'))
      ..add(const LibrarySearchChanged('absent'));
    await _until(bloc, (s) => s.text == 'absent' && _ready(s, planning));
    expect(f.titleReads - before, 1);
    expect(bloc.state.tabs[reading]!.requestedLimit, 120);
    bloc.add(const LibrarySearchChanged('  ABSENT  '));
    await _drain();
    expect(f.titleReads - before, 1);
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.page!.entries.isEmpty);
    expect(bloc.state.tabs[reading]!.requestedLimit, 40);
    expect(f.titleReads - before, 2);
  });

  test('uncancellable A-B-A and data changes reject late page results', () async {
    f.seed(2);
    final barrier = Barrier();
    f.readBarrier = barrier;
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await barrier.reached.future;
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => s.activeId == planning);
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => s.activeId == reading);
    f.records.removeLast();
    f.changes.add(null);
    await _drain();
    barrier.release.complete();
    await _until(bloc, (s) => _ready(s, reading));
    expect(bloc.state.tabs[reading]!.page!.entries.single.id, 'item-0');
    expect(bloc.state.tabs[planning]?.page?.entries ?? [], isEmpty);
  });

  test('filter locale and deletion supersede uncancellable expansion and selection', () async {
    f.seed(81);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    final barrier = Barrier();
    f.readBarrier = barrier;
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
    const custom = '00000000-0000-4000-8000-0000000000ff';
    f.dictionary.add(_bookmark(custom, 'Added'));
    f.labels.add(null);
    await _until(bloc, (s) => s.bookmarks.any((b) => b.id == custom));
    final deletion = Barrier();
    f.readBarrier = deletion;
    bloc.add(const LibraryBookmarkSelected(custom));
    await deletion.reached.future;
    f.dictionary.removeLast();
    f.labels.add(null);
    await _until(bloc, (s) => s.activeId != custom && !s.tabs.containsKey(custom));
    deletion.release.complete();
    await _until(bloc, (s) => s.activeId != null && _ready(s, s.activeId!));
    expect(bloc.state.tabs.containsKey(custom), isFalse);
  });

  test('commits refresh the loaded size and new hidden filters release failure gating', () async {
    f.seed(81);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    f.failRead = true;
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.requestedLimit, 120);
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
    final dataset = bloc.state.tabs[reading]!.dataset;
    f.changes.add(null);
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.dataset > dataset);
    expect(bloc.state.tabs[reading]!.requestedLimit, 80);
    expect(bloc.state.tabs[reading]!.page!.entries, hasLength(80));
    f.failRead = true;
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
    f.failRead = true;
    final bloc = f.open()..add(const LibraryStarted());
    await _until(bloc, (s) => s.tabs[reading]?.error != null);
    expect(bloc.state.tabs[reading]!.page, isNull);
    final reads = f.titleReads;
    await _nextPage(bloc, reading);
    expect(f.titleReads, reads);
    final barrier = Barrier();
    f.readBarrier = barrier;
    bloc.add(const LibraryRetryRequested());
    await barrier.reached.future;
    await bloc.close();
    barrier.release.complete();
    await _drain();
    expect(bloc.state.tabs[reading]!.page, isNull);
  });
  test('startup is explicit and equivalent debounced intent never reads', () async {
    final bloc = f.open();
    addTearDown(bloc.close);
    await _drain();
    expect(bloc.state.bookmarksStatus, LibraryBookmarksStatus.initial);
    expect(bloc.state.tabs, isEmpty);
    final before = f.titleReads;
    bloc
      ..add(const LibraryStarted())
      ..add(const LibraryStarted());
    await _until(bloc, (s) => _ready(s, reading));
    expect(f.titleReads, before + 1);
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
      f.titleReads,
      before + 1,
      reason: 'Reverting pending input to applied text cancels the pending edit.',
    );

    bloc
      ..add(const LibrarySearchChanged('  ABSENT  '))
      ..add(const LibrarySortChanged(LibraryTitleSort()));
    await _until(bloc, (s) => _ready(s, reading) && s.sort is LibraryTitleSort);
    expect(bloc.state.text, isEmpty);
    await _until(bloc, (s) => _ready(s, reading) && s.text == 'absent');
    final settled = f.titleReads;
    bloc
      ..add(const LibrarySearchChanged(' absent '))
      ..add(const LibrarySortChanged(LibraryTitleSort()))
      ..add(const LibraryLocaleChanged('en'))
      ..add(LibraryBookmarkSelected(reading));
    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(f.titleReads, settled);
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
    f.seed(81);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    for (final id in [planning, 'unknown']) {
      await _nextPage(bloc, id);
    }
    final initial = bloc.state.tabs[reading]!.data;
    final barrier = Barrier();
    f.readBarrier = barrier;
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
    f.failRead = true;
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading], isA<LibraryTabFailure>());
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
    expect(bloc.state.tabs[reading]!.requestedLimit, 120);
    final reads = f.titleReads;
    await _nextPage(bloc, reading);
    expect(f.titleReads, reads);
    bloc.add(const LibraryRetryRequested());
    await _until(bloc, (s) => _ready(s, reading) && s.tabs[reading]!.loadedLimit == 120);
    await _nextPage(bloc, reading);
    expect(bloc.state.tabs[reading]!.page!.hasMore, isFalse);
  });

  test('cached selection cancels paging before held read ends without another read', () async {
    f.seed(41);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    bloc.add(LibraryBookmarkSelected(planning));
    await _until(bloc, (s) => _ready(s, planning));
    final cached = bloc.state.tabs[planning];
    bloc.add(LibraryBookmarkSelected(reading));
    await _until(bloc, (s) => _ready(s, reading));
    final retained = bloc.state.tabs[reading]!.data;
    final barrier = Barrier();
    f.readBarrier = barrier;
    final expansion = _nextPage(bloc, reading);
    await barrier.reached.future;
    final reads = f.titleReads;
    bloc.add(LibraryBookmarkSelected(planning));
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    expect(bloc.state.activeId, planning);
    expect(identical(bloc.state.tabs[planning], cached), isTrue);
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
    expect(bloc.state.tabs[reading]!.requestedLimit, 40);
    expect(f.titleReads, reads);
    barrier.release.complete();
    await _drain();
    await _drain();
    expect(identical(bloc.state.tabs[planning], cached), isTrue);
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
  });

  test('invalidation cancels paging before held read and refreshes loaded size', () async {
    f.seed(81);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    await _nextPage(bloc, reading);
    final barrier = Barrier();
    f.readBarrier = barrier;
    final expansion = _nextPage(bloc, reading);
    await barrier.reached.future;
    f.records[0] = const LibraryCard('item-0', 'external invalidation', null);
    f.changes.add(null);
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    expect(bloc.state.tabs[reading]!.requestedLimit, 80);
    barrier.release.complete();
    await _until(
      bloc,
      (s) =>
          _ready(s, reading) &&
          s.tabs[reading]!.page!.entries.any(
            (entry) => entry.title == 'external invalidation',
          ),
    );
    expect(bloc.state.tabs[reading]!.loadedLimit, 80);
  });

  test('deleted paging tab settles while a read is held and cannot restore its cache', () async {
    const custom = '00000000-0000-4000-8000-0000000000ff';
    f.dictionary.add(_bookmark(custom, 'Added'));
    f.labels.add(null);
    f.seed(41);
    final bloc = f.open()..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => s.bookmarksStatus == LibraryBookmarksStatus.ready);
    bloc.add(const LibraryBookmarkSelected(custom));
    await _until(bloc, (s) => _ready(s, custom));
    final barrier = Barrier();
    f.readBarrier = barrier;
    final expansion = _nextPage(bloc, custom);
    await barrier.reached.future;
    f.dictionary.removeLast();
    f.labels.add(null);
    await _until(bloc, (s) => s.activeId != custom && !s.tabs.containsKey(custom));
    await expansion;
    expect(barrier.release.isCompleted, isFalse);
    barrier.release.complete();
    await _until(bloc, (s) => s.activeId != null && _ready(s, s.activeId!));
    expect(bloc.state.tabs.containsKey(custom), isFalse);
  });

  test('close acknowledges active and queued pagers before held read ends', () async {
    f.seed(41);
    final bloc = f.open()..add(const LibraryStarted());
    await _until(bloc, (s) => _ready(s, reading));
    final retained = bloc.state.tabs[reading]!.data;
    final barrier = Barrier();
    f.readBarrier = barrier;
    final active = _nextPage(bloc, reading);
    await barrier.reached.future;
    final queued = _nextPage(bloc, reading);
    await bloc.close().timeout(const Duration(seconds: 10));
    await Future.wait([active, queued]);
    expect(barrier.release.isCompleted, isFalse);
    await _nextPage(bloc, reading);
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);
    barrier.release.complete();
    await _drain();
    await _drain();
    expect(identical(bloc.state.tabs[reading]!.data, retained), isTrue);

    final immediate = f.open()..add(const LibraryStarted());
    final pending = _nextPage(immediate, reading);
    await immediate.close();
    await pending;
  });

  test('overlapping dictionary retries own one replacement without title retries', () async {
    f.seed(1);
    final bookmarks = _ControlledBookmarks(f);
    final bloc = f.open(bookmarks)..add(const LibraryStarted());
    addTearDown(bloc.close);
    await _until(bloc, (s) => _ready(s, reading));
    final retained = bloc.state.tabs[reading];
    final reads = f.titleReads;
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
    expect(f.titleReads, reads);
    f.dictionary[0] = _bookmark(reading, 'Recovery delivery');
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
      f.titleReads,
      reads,
      reason: 'A retry during dictionary recovery must not fall through to title retry.',
    );
    await bloc.close();
    expect(bookmarks.activeWatches, 0);
    expect(bookmarks.cancelledWatches, 2);
  });

  test('close during held dictionary recovery admits no replacement watch', () async {
    final bookmarks = _ControlledBookmarks(f);
    final bloc = f.open(bookmarks)..add(const LibraryStarted());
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
