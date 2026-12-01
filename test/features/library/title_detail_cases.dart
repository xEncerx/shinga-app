part of 'library_test.dart';

final class _DetailCatalog implements SourceCatalogApi {
  _DetailCatalog(this.sources);
  final FixtureSources sources;
  Uri? initialUrl;
  int readCalls = 0;

  @override
  Future<SourceResult<CatalogTitleDetails>> getTitle(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  }) async => sources.success(LibraryKey(title.source.pluginId, title.titleId));

  @override
  Future<SourceResult<Uri>> getInitialReadUrl(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  }) async {
    readCalls++;
    final url = initialUrl;
    return url == null
        ? const SourceUnsupported<Uri>()
        : SourceSuccess(
            url,
            sources.success(LibraryKey(title.source.pluginId, title.titleId)).environment,
          );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _PendingReadCatalog implements SourceCatalogApi {
  final entered = Completer<void>();
  final result = Completer<SourceResult<Uri>>();
  PluginCancellationToken? token;
  int calls = 0;

  @override
  Future<SourceResult<Uri>> getInitialReadUrl(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  }) {
    calls++;
    token = cancellation;
    entered.complete();
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _PendingEntryRepository implements LibraryRepository {
  final attached = Completer<void>();
  final cancelled = Completer<void>();
  late final stream = StreamController<LibraryEntry?>(
    onListen: attached.complete,
    onCancel: cancelled.complete,
  );

  @override
  Stream<LibraryEntry?> watchEntry(String id) => stream.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TrackedBookmarks implements LibraryBookmarks {
  final cancelled = Completer<void>();
  late final _stream = StreamController<List<LibraryBookmark>>(
    onCancel: cancelled.complete,
  );

  @override
  Stream<List<LibraryBookmark>> watch() => _stream.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FixedEntryRepository implements LibraryRepository {
  _FixedEntryRepository(this.entry);
  final LibraryEntry entry;
  final cancelled = Completer<void>();

  @override
  Stream<LibraryEntry?> watchEntry(String id) {
    late final StreamController<LibraryEntry?> stream;
    stream = StreamController<LibraryEntry?>(
      onListen: () => stream.add(entry),
      onCancel: cancelled.complete,
    );
    return stream.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ReadingTestRouter extends ar.RootStackRouter {
  final _detailPage = ar.PageInfo(
    'ReadingDetailTestRoute',
    builder: (_) => const TitleDetailReadingScope(
      child: material.Scaffold(body: _AdaptiveReadingTestContent()),
    ),
  );
  final _readerPage = ar.PageInfo(
    WebviewReaderRoute.name,
    builder: (_) => const _ReaderTestPage(),
  );

  @override
  List<ar.AutoRoute> get routes => [
    ar.AutoRoute(page: _detailPage, path: '/', initial: true),
    ar.AutoRoute(page: _readerPage, path: '/reader'),
  ];
}

final class _ReaderTestPage extends material.StatelessWidget {
  const _ReaderTestPage();

  @override
  material.Widget build(material.BuildContext context) => material.Scaffold(
    body: material.Center(
      child: material.TextButton(
        onPressed: () => material.Navigator.of(context).pop('https://reader.example/next'),
        child: const material.Text('Return from reader'),
      ),
    ),
  );
}

final class _AdaptiveReadingTestContent extends material.StatelessWidget {
  const _AdaptiveReadingTestContent();

  @override
  material.Widget build(material.BuildContext context) => material.LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth < 700
        ? const material.Padding(
            padding: material.EdgeInsets.all(16),
            child: TitleDetailReadingSection(title: 'Example title'),
          )
        : const material.Center(
            child: material.SizedBox(
              width: 400,
              child: TitleDetailReadingSection(title: 'Example title'),
            ),
          ),
  );
}

Future<void> _pumpReadingPage(
  WidgetTester tester,
  TitleDetailCubit controller,
  AppSettingsCubit settings,
  _ReadingTestRouter router,
) async {
  await tester.pumpWidget(
    translations.TranslationProvider(
      child: bloc.MultiBlocProvider(
        providers: [
          bloc.BlocProvider<TitleDetailCubit>.value(value: controller),
          bloc.BlocProvider<AppSettingsCubit>.value(value: settings),
        ],
        child: material.MaterialApp.router(
          theme: kit.AppTheme.lightTheme(),
          routerConfig: router.config(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _titleDetailTests(LibraryFixture Function() fixture) {
  test('unsaved bookmark does not overwrite a concurrent membership winner', () async {
    final f = fixture();
    const key = LibraryKey('source.a', 'title');
    final source = SourceReference(pluginId: key.pluginId, installationId: 'installation-source.a');
    final controller = TitleDetailCubit(library: f.library, catalog: _DetailCatalog(f.sources));
    final entered = Completer<void>();
    final release = Completer<void>();
    try {
      await controller.load(TitleDetailTarget.source(SourceTitleReference(source, key.titleId)));
      f.sources.request = (key) async {
        if (!entered.isCompleted) {
          entered.complete();
          await release.future;
        }
        return f.sources.success(key);
      };
      final pending = controller.submitBookmark(Object(), null, BuiltinBookmark.reading.id);
      await entered.future;
      final winner = await f.library.add(key, bookmarkId: BuiltinBookmark.planning.id);
      release.complete();
      await pending;
      expect(controller.state.mutation, isA<TitleMutation$Failure>());
      expect((await f.library.get(winner))!.userState.bookmarkId, BuiltinBookmark.planning.id);
    } finally {
      if (!release.isCompleted) release.complete();
      f.sources.request = null;
      await controller.close();
    }
  });

  test(
    'removing a saved title clears membership and personal data while retaining source',
    () async {
      final f = fixture();
      const key = LibraryKey('source.a', 'title');
      final id = await f.add();
      await f.library.edits.note(id, 'Personal note');
      await f.library.edits.rating(id, 7);
      await f.library.edits.chapter(id, '12');
      await f.library.edits.metadataPatch(id, {
        LibraryField.title: const LibraryOverride.replace('Personal title'),
      });
      final controller = TitleDetailCubit(library: f.library, catalog: _DetailCatalog(f.sources));
      try {
        await controller.load(TitleDetailTarget.saved(id));
        await controller.submitRemove(Object(), 'wrong-id');
        expect(controller.state.mutation, isA<TitleMutation$Failure>());
        expect((await f.library.get(id))!.userState.note, 'Personal note');
        expect(controller.state.data?.entry?.id, id);

        final removed = controller.stream.firstWhere((state) => state.data?.entry == null);
        await controller.submitRemove(Object(), id);
        final state = await removed;
        expect(await f.library.get(id), isNull);
        expect(await f.library.refs([key]), isEmpty);
        expect(await f.count('library_user_state'), 0);
        expect(await f.count('library_overrides'), 0);
        expect(
          state.data!.metadata.value(LibraryField.title, FixtureSources.locale),
          'Source title',
        );
        expect(state.displayedRating, isNull);
      } finally {
        await controller.close();
      }
    },
  );

  testWidgets('resizing during URL lookup retains one reader navigation', (tester) async {
    final f = fixture();
    final id = (await tester.runAsync(f.add))!;
    final catalog = _PendingReadCatalog();
    final controller = TitleDetailCubit(library: f.library, catalog: catalog);
    final settings = (await tester.runAsync(() async {
      final settings = AppSettingsCubit(AppSettingsRepositoryImpl(f.database.appSettingsDao));
      await settings.stream.firstWhere((state) => state.hasLoaded);
      return settings;
    }))!;
    addTearDown(() async {
      if (!catalog.result.isCompleted) {
        catalog.result.complete(const SourceUnsupported<Uri>());
      }
      await tester.runAsync(() async {
        if (!controller.isClosed) await controller.close();
        if (!settings.isClosed) await settings.close();
      });
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.runAsync(() => controller.load(TitleDetailTarget.saved(id)));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const ui.Size(450, 700);
    await _pumpReadingPage(tester, controller, settings, _ReadingTestRouter());

    await tester.tap(find.byType(kit.SaPrimaryButton));
    await tester.pump();
    expect(catalog.calls, 1);
    tester.view.physicalSize = const ui.Size(1100, 700);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(kit.SaPrimaryButton));
    await tester.pump();
    expect(catalog.calls, 1);

    catalog.result.complete(
      SourceSuccess(
        Uri.parse('https://reader.example/start'),
        f.sources.success(const LibraryKey('source.a', 'title')).environment,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Return from reader'), findsOneWidget);
    await tester.tap(find.text('Return from reader'));
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailEditDialog), findsOneWidget);
    expect(find.text('Return from reader'), findsNothing);
    await tester.pumpWidget(const material.SizedBox.shrink());
    await tester.runAsync(() async {
      await controller.close();
      await settings.close();
    });
  });

  test('close cancels and drains a pending reader URL lookup', () async {
    final f = fixture();
    final id = await f.add();
    final catalog = _PendingReadCatalog();
    final controller = TitleDetailCubit(library: f.library, catalog: catalog);
    await controller.load(TitleDetailTarget.saved(id));
    final read = controller.resolveReadUrl('Example title');
    final rejected = expectLater(read, completion(isNull));
    await catalog.entered.future;
    var closed = false;
    final closing = controller.close().then((_) => closed = true);
    await Future<void>.delayed(Duration.zero);
    expect(catalog.token!.isCancelled, isTrue);
    expect(closed, isFalse);
    catalog.result.complete(const SourceUnsupported<Uri>());
    await rejected;
    await closing;
    expect(controller.isClosed, isTrue);
  });

  test('cancellation failure still releases subscriptions and closes once', () async {
    final f = fixture();
    final id = await f.add();
    final entry = (await f.library.get(id))!;
    final repository = _FixedEntryRepository(entry);
    final bookmarks = _TrackedBookmarks();
    final library = LibraryApplication(
      repository: repository,
      sources: f.sources,
      bookmarks: bookmarks,
      edits: f.library.edits,
      assets: f.library.assets,
      disposeLocal: () async {},
    );
    final catalog = _PendingReadCatalog();
    final controller = TitleDetailCubit(library: library, catalog: catalog);
    await controller.load(TitleDetailTarget.saved(id));
    final read = controller.resolveReadUrl('Example title');
    final readResult = expectLater(read, completion(isNull));
    await catalog.entered.future;
    catalog.token!.register(() => throw StateError('Cancellation listener failed'));
    final first = controller.close();
    final second = controller.close();
    final firstError = expectLater(first, throwsStateError);
    final secondError = expectLater(second, throwsStateError);
    catalog.result.complete(const SourceUnsupported<Uri>());
    await readResult;
    await firstError;
    await secondError;
    expect(bookmarks.cancelled.isCompleted, isTrue);
    expect(repository.cancelled.isCompleted, isTrue);
    expect(controller.isClosed, isTrue);
    await bookmarks._stream.close();
    await library.dispose();
  });

  test('closing during the first saved-entry observation settles its load', () async {
    final f = fixture();
    final repository = _PendingEntryRepository();
    final library = LibraryApplication(
      repository: repository,
      sources: f.sources,
      bookmarks: f.library.bookmarks,
      edits: f.library.edits,
      assets: f.library.assets,
      disposeLocal: () async {},
    );
    final controller = TitleDetailCubit(library: library, catalog: _DetailCatalog(f.sources));
    final load = controller.load(const TitleDetailTarget.saved('pending'));
    await repository.attached.future;
    await controller.close();
    await load;
    expect(repository.cancelled.isCompleted, isTrue);
    await repository.stream.close();
    await library.dispose();
  });

  test('saved reading URL wins, then source URL, then search fallback', () async {
    final f = fixture();
    final id = await f.add();
    final catalog = _DetailCatalog(f.sources)
      ..initialUrl = Uri.parse('https://reader.example/start');
    await f.library.edits.readUrl(id, 'https://saved.example/page');
    final controller = TitleDetailCubit(library: f.library, catalog: catalog);
    try {
      await controller.load(TitleDetailTarget.saved(id));
      expect(await controller.resolveReadUrl('Example title'), 'https://saved.example/page');
      expect(catalog.readCalls, 0);
      final cleared = controller.stream.firstWhere((s) => s.data?.entry?.userState.readUrl == '');
      await f.library.edits.readUrl(id, '');
      await cleared;
      expect(await controller.resolveReadUrl('Example title'), 'https://reader.example/start');
      catalog.initialUrl = null;
      expect(
        await controller.resolveReadUrl('Example title'),
        'https://www.google.com/search?q=Example+title',
      );
    } finally {
      await controller.close();
    }
  });

  test('note failure retains the draft and retries without duplicate writes', () async {
    final f = fixture();
    final id = await f.add();
    final controller = TitleDetailCubit(library: f.library, catalog: _DetailCatalog(f.sources));
    final session = Object();
    try {
      await controller.load(TitleDetailTarget.saved(id));
      f.trace.failOn = SqlBoundary.editState;
      await controller.submitNote(session, id, 'draft **markdown**');
      expect(controller.state.mutation, isA<TitleMutation$Failure>());
      expect((await f.library.get(id))!.userState.note, isEmpty);
      final barrier = Barrier();
      f.trace.holdOn = SqlBoundary.editState;
      f.trace.statementBarrier = barrier;
      final retry = controller.submitNote(session, id, 'draft **markdown**');
      await barrier.reached.future;
      await controller.submitNote(session, id, 'duplicate');
      expect(controller.state.mutation, isA<TitleMutation$Pending>());
      barrier.release.complete();
      await retry;
      expect(controller.state.mutation, isA<TitleMutation$Success>());
      expect((await f.library.get(id))!.userState.note, 'draft **markdown**');
    } finally {
      await controller.close();
    }
  });

  test('latest rating intent survives an earlier pending commit', () async {
    final f = fixture();
    final id = await f.add();
    final controller = TitleDetailCubit(library: f.library, catalog: _DetailCatalog(f.sources));
    final barrier = Barrier();
    try {
      await controller.load(TitleDetailTarget.saved(id));

      f.trace.holdOn = SqlBoundary.editState;
      f.trace.statementBarrier = barrier;
      controller.rate(1);
      await barrier.reached.future;
      controller.rate(4);
      expect(controller.state.displayedRating, 4);
      final settled = controller.stream.firstWhere(
        (s) => !s.ratingPending && s.displayedRating == 4,
      );
      barrier.release.complete();
      await settled;
      expect((await f.library.get(id))!.userState.rating, 4);
    } finally {
      if (!barrier.release.isCompleted) barrier.release.complete();
      await controller.close();
    }
  });

  test('closing drains the latest rating behind an earlier pending commit', () async {
    final f = fixture();
    final id = await f.add();
    final controller = TitleDetailCubit(library: f.library, catalog: _DetailCatalog(f.sources));
    final barrier = Barrier();
    try {
      await controller.load(TitleDetailTarget.saved(id));
      f.trace.holdOn = SqlBoundary.editState;
      f.trace.statementBarrier = barrier;
      controller.rate(1);
      await barrier.reached.future;
      controller.rate(4);
      final close = controller.close();
      barrier.release.complete();
      await close;
      expect((await f.library.get(id))!.userState.rating, 4);
    } finally {
      if (!barrier.release.isCompleted) barrier.release.complete();
      if (!controller.isClosed) await controller.close();
    }
  });
}
