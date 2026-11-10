import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:auto_route/auto_route.dart' as ar;
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:flutter_bloc/flutter_bloc.dart' as bloc;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/core/router/app_router.dart' show WebviewReaderRoute;
import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/application/library_bookmarks.dart';
import 'package:shinga/features/library/data/library_image_files.dart';
import 'package:shinga/features/library/data/repositories/library_repository_impl.dart';
import 'package:shinga/features/library/data/snapshot_codec.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/domain/library_repository.dart';
import 'package:shinga/features/library/domain/library_sources.dart';
import 'package:shinga/features/library/presentation/state/library_controller.dart';
import 'package:shinga/features/plugins/domain/source_catalog.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';
import 'package:shinga/features/settings/data/repositories/app_settings_repository_impl.dart';
import 'package:shinga/features/settings/presentation/state/app_settings_controller.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_edit_dialog.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_personal_sections.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_read_button.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/translations.g.dart' as translations;
import 'package:ui_kit/ui_kit.dart' as kit;

part 'library_browser_cases.dart';
part 'title_detail_cases.dart';

Object? _metadataValue(Object? value) => switch (value) {
  LocalizedText(:final values) => values,
  UrlLibraryCover(:final url) => url,
  AssetLibraryCover(:final assetId) => assetId,
  SourceLibraryCover(:final cover) => (cover.originalUrl, cover.thumbnailUrl),
  List() => value.map(_metadataValue).toList(),
  _ => value,
};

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

/// Persistence transitions used by real-SQL fault/barrier instrumentation.
enum SqlBoundary {
  /// Initial dependent state publication.
  createState,

  /// Dictionary removal after reassignment.
  removeBookmark,

  /// Logical binding replacement.
  replaceBinding,

  /// A field-scoped personal edit.
  editState,

  /// Aggregate revision publication.
  advanceRevision,

  /// Durable image preparation marker.
  beginAsset,

  /// Ready image metadata publication.
  publishAsset,

  /// Portable publication after a dictionary row changed within its transaction.
  dictionaryPublication,
}

/// Observes executed SQL without pinning ORM whitespace, quoting or column order.
final class SqlTrace extends QueryInterceptor {
  /// Actual SELECT statements used for bounded-query measurement.
  final List<String> selects = [];

  /// Bound parameters of actual title reads, exposing hidden-bookmark queries.
  final List<List<Object?>> titleReadArguments = [];

  /// One-shot publication failure at an observable persistence transition.
  SqlBoundary? failOn;

  /// One-shot statement admission barrier.
  SqlBoundary? holdOn;

  /// Acknowledged barrier paired with [holdOn].
  Barrier? statementBarrier;

  /// Acknowledged native commit handoff.
  Barrier? commitBarrier;

  /// One-shot barrier after a real bounded title SELECT has completed.
  Barrier? readBarrier;

  /// Injects a bounded-read failure without replacing the repository.
  bool failRead = false;

  /// Counts only actual bounded title SQL, excluding dictionary/asset queries.
  int get titleReads => selects
      .where(
        (sql) =>
            sql.toLowerCase().contains('join "library_snapshots"') &&
            sql.toLowerCase().contains('limit'),
      )
      .length;
  SqlBoundary? _boundary(String statement) {
    final sql = statement.replaceAll('"', '').toLowerCase();
    final match = RegExp(r'\b(insert(?: or \w+)? into|update|delete from)\s+library_(\w+)')
        .firstMatch(sql);
    if (match == null) return null;
    final operation = match[1]!;
    final table = match[2]!;
    if (operation.startsWith('insert')) {
      return switch (table) {
        'user_state' => SqlBoundary.createState,
        'asset_operations' => SqlBoundary.beginAsset,
        'assets' => SqlBoundary.publishAsset,
        'changes' => SqlBoundary.dictionaryPublication,
        _ => null,
      };
    }
    if (operation == 'delete from' && table == 'bookmarks') return SqlBoundary.removeBookmark;
    if (operation == 'update' && table == 'user_state') return SqlBoundary.editState;
    if (operation == 'update' && table == 'entries') {
      if (sql.contains('plugin_id')) return SqlBoundary.replaceBinding;
      if (sql.contains('revision')) return SqlBoundary.advanceRevision;
    }
    return null;
  }

  Future<void> _before(String statement) async {
    final boundary = _boundary(statement);
    if (holdOn != null && boundary == holdOn) {
      holdOn = null;
      await statementBarrier!.hold();
    }
    if (failOn != null && boundary == failOn) {
      failOn = null;
      throw StateError('Injected publication failure');
    }
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    selects.add(statement);
    final titleRead =
        statement.toLowerCase().contains('join "library_snapshots"') &&
        statement.toLowerCase().contains('limit');
    if (titleRead) titleReadArguments.add(List.of(args));
    if (titleRead && failRead) {
      failRead = false;
      throw StateError('Injected bounded read failure');
    }
    final barrier = titleRead ? readBarrier : null;
    if (barrier != null) readBarrier = null;
    final rows = await executor.runSelect(statement, args);
    if (barrier != null) await barrier.hold();
    return rows;
  }

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) async {
    await _before(statement);
    await executor.runCustom(statement, args);
  }

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) async {
    await _before(statement);
    return await executor.runInsert(statement, args);
  }

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) async {
    await _before(statement);
    return await executor.runUpdate(statement, args);
  }

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) async {
    await _before(statement);
    return await executor.runDelete(statement, args);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    final barrier = commitBarrier;
    commitBarrier = null;
    if (barrier != null) await barrier.hold();
    await inner.send();
  }
}

/// Complete deterministic provider data for local invariant tests.
final class FixtureSources implements LibrarySources {
  /// Counts calls so offline projections cannot accidentally execute providers.
  int calls = 0;

  /// Changes the latest snapshot independently of overrides.
  String label = 'Source';

  /// Overrides an individual request for controlled source interleavings.
  Future<SourceResult<CatalogTitleDetails>> Function(LibraryKey)? request;

  /// Stable locale used in localized collections.
  static final LocaleTag locale = LocaleTag.tryParse('en')!;

  /// Constructs a nonempty localized value.
  static LocalizedText text(String value) => LocalizedText({locale: value});

  /// Produces all source fields, including protected counters.
  SourceSuccess<CatalogTitleDetails> success(LibraryKey key) {
    final source = SourceReference(
      pluginId: key.pluginId,
      installationId: 'installation-${key.pluginId}',
    );
    return SourceSuccess(
      CatalogTitleDetails(
        preview: CatalogTitlePreview(
          reference: SourceTitleReference(source, key.titleId),
          title: text('$label ${key.titleId}'),
          status: text('Ongoing'),
          cover: CatalogCover(
            originalUrl: Uri.parse('https://example.com/original'),
            thumbnailUrl: Uri.parse('https://example.com/thumb'),
          ),
        ),
        altNames: ['$label alternative', '星の別名', 'Другое имя'],
        type: text('Manga'),
        chapters: 12,
        volumes: 3,
        views: 500,
        favorites: 50,
        rating: 8.5,
        scoredBy: 10,
        releasedAt: DateTime.utc(2020),
        endedAt: DateTime.utc(2025),
        genres: [text('Action')],
        categories: [text('Color')],
        authors: const ['Author'],
        description: text('Description'),
      ),
      SourceEnvironment(
        source: source,
        digest: 'digest-$label',
        settingsRevision: 7,
        locale: locale,
      ),
    );
  }

  @override
  Future<SourceResult<CatalogTitleDetails>> fetch(
    LibraryKey key, {
    PluginCancellationToken? cancellation,
  }) async {
    calls++;
    return await (request?.call(key) ?? Future.value(success(key)));
  }
}

/// File-backed production application fixture; no in-memory alternate repository.
final class LibraryFixture {
  LibraryFixture._(this.directory);

  /// Directory survives application/database close and reopen.
  final Directory directory;

  /// Real SQL tracer for this connection.
  late SqlTrace trace;

  /// Production app database.
  late AppDatabase database;

  /// Controlled source dependency; direct smoke separately uses D4rt.
  final sources = FixtureSources();

  /// Production application facade.
  late LibraryApplication library;

  /// Permanent test-owned image directory, separate from the application API.
  Directory get assetDirectory => Directory('${directory.path}/assets');

  /// Opens a new independent real SQLite fixture.
  static Future<LibraryFixture> open() async {
    final fixture = LibraryFixture._(await Directory.systemTemp.createTemp('library-test-'));
    await fixture.reopen();
    return fixture;
  }

  /// Reopens the same persistent files after [close].
  Future<void> reopen() async {
    trace = SqlTrace();
    database = AppDatabase(
      NativeDatabase(
        File('${directory.path}/app.sqlite'),
        setup: AppDatabase.nativeOptions.setup,
      ).interceptWith(trace),
    );
    library = await openLibrary(
      database: database,
      sources: sources,
      files: LibraryImageFiles(assetDirectory),
    );
  }

  /// Drains application work before closing SQLite.
  Future<void> close() async {
    await library.dispose();
    await database.close();
  }

  /// Closes and deletes only the fixture-owned temporary directory.
  Future<void> dispose() async {
    await close();
    await directory.delete(recursive: true);
  }

  /// Adds a default title to the first required builtin bookmark.
  Future<String> add([LibraryKey key = const LibraryKey('source.a', 'title')]) =>
      library.add(key, bookmarkId: BuiltinBookmark.reading.id);

  /// Reads an actual SQL count for durability assertions.
  Future<int> count(String table) async =>
      (await database.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle()).read<int>('n');
}

final class _FailingPublishedFiles extends LibraryImageFiles {
  _FailingPublishedFiles(super.directory);
  bool _fail = true;
  @override
  Future<void> publish(String id) async {
    await super.publish(id);
    if (_fail) {
      _fail = false;
      throw const FileSystemException('Injected filesystem publication failure');
    }
  }
}

/// Exercises consumer-visible local contracts against file-backed SQLite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LibraryFixture f;
  setUp(() async {
    f = await LibraryFixture.open();
  });
  tearDown(() async {
    await f.dispose();
  });
  final failure = isA<LibraryFailure>();
  group('library browser contracts', () => _libraryBrowserTests(() => f));

  test('all supported bookmark icons survive storage and reopening', () async {
    for (final icon in BookmarkIcon.values) {
      await f.library.bookmarks.create(
        name: 'Icon ${icon.index}',
        argb: 0xff123456,
        iconKey: icon,
        order: icon.index,
      );
    }
    await f.close();
    await f.reopen();
    final stored = await f.library.bookmarks.getAll();
    for (final icon in BookmarkIcon.values) {
      expect(
        stored.singleWhere((bookmark) => bookmark.nameOverride == 'Icon ${icon.index}').iconKey,
        icon,
      );
    }
  });
  group('title detail contracts', () => _titleDetailTests(() => f));

  test('malformed stored snapshot is reported as a storage failure', () async {
    final id = await f.add();
    final snapshotId = (await f.library.get(id))!.snapshot.id;
    await f.database.customStatement(
      'UPDATE library_snapshots SET payload = ? WHERE id = ?',
      ['{}', snapshotId],
    );
    await expectLater(f.library.get(id), throwsA(isA<LibraryStorageFailure>()));
  });

  test('malformed snapshot fields and overrides remain typed storage failures', () async {
    final id = await f.add();
    final snapshot = (await f.library.get(id))!.snapshot;
    final original = SnapshotCodec.encode(snapshot);
    final invalidFields = jsonDecode(original) as Map<String, dynamic>;
    (invalidFields['fields'] as Map<String, dynamic>)['authors'] = 12;
    await f.database.customStatement(
      'UPDATE library_snapshots SET payload = ? WHERE id = ?',
      [jsonEncode(invalidFields), snapshot.id],
    );
    await expectLater(f.library.get(id), throwsA(isA<LibraryStorageFailure>()));

    final missingFields = jsonDecode(original) as Map<String, dynamic>;
    (missingFields['fields'] as Map<String, dynamic>).remove('categories');
    await f.database.customStatement(
      'UPDATE library_snapshots SET payload = ? WHERE id = ?',
      [jsonEncode(missingFields), snapshot.id],
    );
    await expectLater(f.library.get(id), throwsA(isA<LibraryStorageFailure>()));

    await f.database.customStatement(
      'UPDATE library_snapshots SET payload = ? WHERE id = ?',
      [original, snapshot.id],
    );
    await f.database.customStatement(
      "INSERT INTO library_overrides(entry_id, field, value) VALUES (?, 'authors', '12')",
      [id],
    );
    await expectLater(f.library.get(id), throwsA(isA<LibraryStorageFailure>()));
  });

  test('invalid localized and cover overrides report storage failures', () async {
    final id = await f.add();
    for (final (field, value) in [
      ('title', '{}'),
      ('title', '{"en":"  "}'),
      ('cover', '{"kind":"url","url":"file:///tmp/cover"}'),
    ]) {
      await f.database.customStatement(
        'INSERT OR REPLACE INTO library_overrides(entry_id, field, value) VALUES (?, ?, ?)',
        [id, field, value],
      );
      await expectLater(f.library.get(id), throwsA(isA<LibraryStorageFailure>()));
      await f.database.customStatement(
        'DELETE FROM library_overrides WHERE entry_id = ? AND field = ?',
        [id, field],
      );
    }
  });

  test('bounded DB prefixes filter all effective names and preserve page boundaries', () async {
    final ids = <String>[];
    for (var i = 0; i < 7; i++) {
      ids.add(await f.add(LibraryKey('source.pages', 'title-$i')));
      await (f.database.update(
        f.database.libraryEntriesTable,
      )..where((t) => t.id.equals(ids.last))).write(
        LibraryEntriesTableCompanion(
          updatedAt: Value(DateTime.utc(2020).add(Duration(seconds: i))),
        ),
      );
    }
    final calls = f.sources.calls;
    final first = await f.library.watchQuery(const LibraryQuery(), limit: 3).first;
    expect(first.entries.map((e) => e.id), ids.reversed.take(3));
    expect(first.hasMore, isTrue);
    final expanded = await f.library.watchQuery(const LibraryQuery(), limit: 6).first;
    expect(expanded.entries.map((e) => e.id), ids.reversed.take(6));
    expect(expanded.entries.map((e) => e.id).toSet(), hasLength(6));
    expect(f.trace.selects.last.toLowerCase(), contains('limit'));
    await f.library.edits.metadata(
      ids.last,
      LibraryField.title,
      LibraryOverride.replace(
        LocalizedText({
          LocaleTag.tryParse('ru')!: 'Русское имя',
          LocaleTag.tryParse('en')!: 'Other name',
        }),
      ),
    );
    await f.library.edits.metadata(
      ids.last,
      LibraryField.alternativeTitles,
      const LibraryOverride.replace(['私の別名', 'literal %_']),
    );
    expect(
      (await f.library.watchQuery(const LibraryQuery(text: '私の別名'), limit: 2).first).entries.map(
        (e) => e.id,
      ),
      [ids.last],
    );
    expect(
      (await f.library.watchQuery(const LibraryQuery(text: 'other NAME'), limit: 2).first).entries
          .map((e) => e.id),
      [ids.last],
    );
    expect(
      (await f.library.watchQuery(const LibraryQuery(text: '%_'), limit: 2).first).entries.map(
        (e) => e.id,
      ),
      [ids.last],
    );
    await f.library.edits.metadata(
      ids.last,
      LibraryField.alternativeTitles,
      const LibraryOverride.replace(<String>[]),
    );
    expect(
      (await f.library.watchQuery(const LibraryQuery(text: '私の別名'), limit: 2).first).entries,
      isEmpty,
    );
    expect(f.sources.calls, calls, reason: 'Names and pagination are entirely local.');
  });

  test('query watches include unloaded moves, favorites and effective-name changes', () async {
    final first = await f.add(const LibraryKey('source.query', 'first'));
    final second = await f.add(const LibraryKey('source.query', 'second'));
    await f.library.edits.bookmark(second, BuiltinBookmark.planning.id);
    final states = StreamIterator(
      f.library.watchQuery(
        LibraryQuery(bookmarkId: BuiltinBookmark.reading.id, favoriteOnly: true, text: 'needle'),
        limit: 1,
      ),
    );
    try {
      expect(await states.moveNext(), isTrue);
      expect(states.current.entries, isEmpty);
      await f.library.edits.metadata(
        second,
        LibraryField.alternativeTitles,
        const LibraryOverride.replace(['needle']),
      );
      await f.library.edits.favorite(second, true);
      await f.library.edits.bookmark(second, BuiltinBookmark.reading.id);
      do {
        expect(await states.moveNext(), isTrue);
      } while (states.current.entries.isEmpty);
      expect(states.current.entries.single.id, second);
      await f.library.edits.metadata(
        first,
        LibraryField.alternativeTitles,
        const LibraryOverride.replace(['needle']),
      );
      await f.library.edits.favorite(first, true);
      await (f.database.update(f.database.libraryEntriesTable)
            ..where((row) => row.id.equals(first)))
          .write(LibraryEntriesTableCompanion(updatedAt: Value(DateTime.utc(2030))));
      do {
        expect(await states.moveNext(), isTrue);
      } while (states.current.entries.single.id != first);
      expect(states.current.hasMore, isTrue);
      await f.library.remove(first);
      do {
        expect(await states.moveNext(), isTrue);
      } while (states.current.entries.single.id != second);
      expect(states.current.hasMore, isFalse);
    } finally {
      await states.cancel();
    }
  });

  test('typed source failures preserve causes and never publish failed library changes', () async {
    final id = await f.add();
    await f.library.edits.note(id, 'kept personal note');
    await f.library.edits.metadata(
      id,
      LibraryField.authors,
      const LibraryOverride.replace(<String>[]),
    );
    final before = (await f.library.get(id))!;
    const other = LibraryKey('source.b', 'failed');
    const causes = <SourceFailureReason>[
      SourceMissing(),
      SourceDisabled(),
      SourceTimedOut(
        diagnostic: SourceDiagnostic(PluginErrorCategory.timeout, 'deadline.expired'),
      ),
      SourceProviderFailure(
        diagnostic: SourceDiagnostic(PluginErrorCategory.pluginException, 'search.schema_pending'),
      ),
    ];
    for (final cause in causes) {
      f.sources.request = (_) async => SourceFailure(cause);
      Matcher rejection(LibraryKey key) => isA<LibrarySourceFailure>()
          .having((error) => error.key, 'requested binding', key)
          .having((error) => error.cause, 'structured cause', same(cause));
      await expectLater(
        f.library.add(other, bookmarkId: BuiltinBookmark.reading.id),
        throwsA(rejection(other)),
      );
      await expectLater(f.library.refresh(id), throwsA(rejection(before.key)));
      await expectLater(f.library.transfer(id, other), throwsA(rejection(other)));
      final after = (await f.library.get(id))!;
      expect(after.key, before.key);
      expect(after.snapshot.id, before.snapshot.id);
      expect(after.revision, before.revision);
      expect(after.userState.note, 'kept personal note');
      expect(after.metadata.value(LibraryField.authors), isEmpty);
      expect(await f.count('library_entries'), 1);
      expect(await f.count('library_snapshots'), 1);
      final dirty = await f.database
          .customSelect(
            "SELECT revision FROM library_changes WHERE entity_kind='entry' AND entity_id=?",
            variables: [Variable<String>(id)],
          )
          .getSingle();
      expect(dirty.read<int>('revision'), before.revision);
    }
  });

  test('complete snapshot, field-scoped state, watches, offline reopen and tombstone', () async {
    final emitted = <List<LibraryEntry>>[];
    final done = Completer<void>();
    final subscription = f.library.watch().listen(emitted.add, onDone: done.complete);
    final id = await f.add();
    final initial = (await f.library.get(id))!;
    expect(initial.id, isNot(initial.key.titleId));
    expect(initial.createdAt.isUtc && initial.updatedAt.isUtc, isTrue);
    expect(initial.snapshot.details.altNames, ['Source alternative', '星の別名', 'Другое имя']);
    expect(initial.snapshot.details.altNames.clear, throwsUnsupportedError);
    final callerNames = ['Owned alias', '星の別名'];
    final owned = CatalogTitleDetails(
      preview: initial.snapshot.details.preview,
      altNames: callerNames,
    );
    callerNames.clear();
    expect(owned.altNames, ['Owned alias', '星の別名']);
    final emptyCallerNames = <String>[];
    final emptyOwned = CatalogTitleDetails(
      preview: initial.snapshot.details.preview,
      altNames: emptyCallerNames,
    );
    emptyCallerNames.add('late');
    expect(emptyOwned.altNames, isEmpty);
    expect(() => emptyOwned.altNames.add('mutation'), throwsUnsupportedError);
    expect(
      initial.snapshot.details.preview.cover!.originalUrl.toString(),
      'https://example.com/original',
    );
    expect(
      initial.snapshot.details.preview.cover!.thumbnailUrl.toString(),
      'https://example.com/thumb',
    );
    expect(initial.metadata.value(LibraryField.cover), isA<SourceLibraryCover>());
    await expectLater(
      f.library.edits.metadata(
        id,
        LibraryField.cover,
        LibraryOverride.replace(initial.metadata.value(LibraryField.cover)!),
      ),
      throwsA(failure),
    );
    expect(initial.snapshot.details.views, 500);
    expect(initial.snapshot.details.favorites, 50);
    expect(initial.snapshot.details.scoredBy, 10);
    expect(initial.snapshot.environment.settingsRevision, 7);
    await Future.wait([
      f.library.edits.note(id, 'note'),
      f.library.edits.favorite(id, true),
      f.library.edits.rating(id, 10),
      f.library.edits.chapter(id, '12.extra'),
      f.library.edits.volume(id, 'volume alpha'),
      f.library.edits.readUrl(id, ' custom://old-source/  '),
    ]);
    final edited = (await f.library.get(id))!;
    expect(edited.revision, initial.revision + 6);
    expect(edited.userState.note, 'note');
    expect(edited.userState.isFavorite, isTrue);
    expect(edited.userState.rating, 10);
    expect(edited.userState.chapter, '12.extra');
    expect(edited.userState.volume, 'volume alpha');
    expect(edited.userState.readUrl, ' custom://old-source/  ');
    expect(edited.snapshot.details.rating, 8.5);
    await expectLater(f.library.edits.rating(id, 0), throwsA(failure));
    await expectLater(f.library.edits.rating(id, 11), throwsA(failure));
    await f.library.edits.rating(id, null);
    final calls = f.sources.calls;
    f.sources.request = (_) async => const SourceFailure(SourceDisabled());
    await f.close();
    await done.future;
    await subscription.cancel();
    await f.reopen();
    expect((await f.library.get(id))!.userState.note, 'note');
    expect(f.sources.calls, calls);
    await expectLater(f.library.refresh(id), throwsA(failure));
    expect((await f.library.get(id))!.snapshot.id, initial.snapshot.id);
    await f.library.remove(id);
    expect(await f.count('library_entries'), 0);
    expect(await f.count('library_snapshots'), 0);
    expect(await f.count('library_user_state'), 0);
    await expectLater(f.library.edits.note(id, 'outside'), throwsA(failure));
    final tombstone = await f.database
        .customSelect("SELECT * FROM library_changes WHERE entity_kind='entry'")
        .getSingle();
    expect(tombstone.read<int>('deleted'), 1);
    expect(
      emitted
          .where((entries) => entries.isNotEmpty)
          .every((entries) => entries.every((e) => e.userState.bookmarkId.isNotEmpty)),
      isTrue,
    );
  });

  test('all thirteen typed overrides inherit replace clear and latest reset', () async {
    final id = await f.add();
    final replacements = <LibraryField<Object>, Object>{
      LibraryField.title: FixtureSources.text('Personal title'),
      LibraryField.alternativeTitles: ['Personal alias', '私の別名', 'Личное имя'],
      LibraryField.description: FixtureSources.text('Personal description'),
      LibraryField.cover: UrlLibraryCover(Uri.parse('https://custom.example/cover')),
      LibraryField.authors: <String>[],
      LibraryField.genres: <LocalizedText>[],
      LibraryField.categories: [FixtureSources.text('Personal category')],
      LibraryField.type: FixtureSources.text('Novel'),
      LibraryField.publicationStatus: FixtureSources.text('Finished'),
      LibraryField.publicationStart: DateTime.utc(2010),
      LibraryField.publicationEnd: DateTime.utc(2011),
      LibraryField.chapterCount: 123,
      LibraryField.volumeCount: 45,
    };
    for (final field in LibraryField.values) {
      expect((await f.library.get(id))!.metadata.override(field).isInherited, isTrue);
      await f.library.edits.metadata(id, field, LibraryOverride.replace(replacements[field]!));
      final metadata = (await f.library.get(id))!.metadata;
      expect(_metadataValue(metadata.value(field)), _metadataValue(replacements[field]));
      if (field == LibraryField.alternativeTitles) {
        expect(
          () => metadata.value(LibraryField.alternativeTitles)!.add('mutation'),
          throwsUnsupportedError,
        );
      }
    }
    final original = (await f.library.get(id))!.snapshot;
    f.sources.label = 'Newest';
    await f.library.refresh(id);
    final refreshed = (await f.library.get(id))!;
    expect(refreshed.snapshot.id, isNot(original.id));
    expect(refreshed.snapshot.details.preview.title.resolve(FixtureSources.locale), 'Newest title');
    expect(
      refreshed.metadata.value(LibraryField.title)!.resolve(FixtureSources.locale),
      'Personal title',
    );
    for (final field in LibraryField.values.where((field) => field.canClear)) {
      await f.library.edits.metadata(id, field, const LibraryOverride<Object>.clear());
      final metadata = (await f.library.get(id))!.metadata;
      expect(metadata.override(field).isInherited, isFalse);
      expect(metadata.value(field), isNull);
    }
    await expectLater(
      f.library.edits.metadata(
        id,
        LibraryField.title,
        const LibraryOverride<LocalizedText>.clear(),
      ),
      throwsA(failure),
    );
    await f.library.edits.metadata(
      id,
      LibraryField.title,
      const LibraryOverride<LocalizedText>.inherit(),
    );
    await f.library.edits.metadata(
      id,
      LibraryField.alternativeTitles,
      const LibraryOverride<List<String>>.inherit(),
    );
    final reset = (await f.library.get(id))!;
    expect(
      reset.metadata.value(LibraryField.title)!.resolve(FixtureSources.locale),
      'Newest title',
    );
    expect(reset.metadata.override(LibraryField.description).isInherited, isFalse);
    expect(reset.metadata.value(LibraryField.description), isNull);
    expect(reset.snapshot.details.description, isNotNull);
    expect(
      reset.metadata.value(LibraryField.alternativeTitles),
      ['Newest alternative', '星の別名', 'Другое имя'],
    );
    await f.close();
    await f.reopen();
    expect((await f.library.get(id))!.metadata.value(LibraryField.authors), isNull);
  });

  test('bookmarks persist presentation, builtin protection and atomic reassignment', () async {
    final initial = await f.library.bookmarks.getAll();
    expect(initial.map((b) => b.builtinKey).toSet(), BuiltinBookmark.values.toSet());
    final custom = await f.library.bookmarks.create(
      name: '  verbatim  ',
      argb: 0xff123456,
      iconKey: BookmarkIcon.clock,
      order: -10,
    );
    final id = await f.library.add(const LibraryKey('a', 'title'), bookmarkId: custom);
    final builtin = BuiltinBookmark.reading.id;
    await f.library.bookmarks.edit(
      builtin,
      name: 'Renamed',
      argb: 0x11223344,
      iconKey: BookmarkIcon.brokenHeart,
    );
    await f.library.bookmarks.reorder([
      custom,
      ...initial.where((b) => b.id != builtin).map((b) => b.id),
      builtin,
    ]);
    await expectLater(f.library.bookmarks.remove(builtin), throwsA(failure));
    await expectLater(f.library.bookmarks.remove(custom), throwsA(failure));
    await expectLater(f.library.bookmarks.remove(custom, reassignTo: custom), throwsA(failure));
    await expectLater(f.library.bookmarks.remove(custom, reassignTo: 'missing'), throwsA(failure));
    expect((await f.library.get(id))!.userState.bookmarkId, custom);
    f.trace.failOn = SqlBoundary.removeBookmark;
    await expectLater(f.library.bookmarks.remove(custom, reassignTo: builtin), throwsStateError);
    expect((await f.library.get(id))!.userState.bookmarkId, custom);
    await f.close();
    await f.reopen();
    final persisted = await f.library.bookmarks.getAll();
    expect(persisted.first.nameOverride, '  verbatim  ');
    final changed = persisted.singleWhere((b) => b.id == builtin);
    expect(changed.nameOverride, 'Renamed');
    expect(changed.argb, 0x11223344);
    expect(changed.iconKey, BookmarkIcon.brokenHeart);
    expect(changed.order, 4);
    expect(changed.revision, 3);
    await f.library.bookmarks.edit(
      builtin,
      name: null,
      argb: changed.argb,
      iconKey: changed.iconKey,
    );
    expect(
      (await f.library.bookmarks.getAll()).singleWhere((b) => b.id == builtin).nameOverride,
      isNull,
    );
    await f.library.bookmarks.remove(custom, reassignTo: builtin);
    expect((await f.library.get(id))!.userState.bookmarkId, builtin);
    expect((await f.library.bookmarks.getAll()).length, 4);
  });

  test('atomic add failures, duplicate races and actual SQLite constraints', () async {
    await expectLater(
      f.library.add(const LibraryKey('a', 'x'), bookmarkId: 'missing'),
      throwsA(failure),
    );
    expect(f.sources.calls, 0);
    f.sources.request = (_) async => const SourceUnsupported();
    await expectLater(f.add(), throwsA(failure));
    expect(await f.count('library_snapshots'), 0);
    f.sources.request = null;
    f.trace.failOn = SqlBoundary.createState;
    await expectLater(f.add(), throwsStateError);
    expect(await f.count('library_entries'), 0);
    expect(await f.count('library_snapshots'), 0);
    final results = await Future.wait([
      f.add().then<Object>((v) => v, onError: (Object e) => e),
      f.add().then<Object>((v) => v, onError: (Object e) => e),
    ]);
    expect(results.whereType<String>().length, 1);
    expect(
      results.whereType<LibraryDuplicateEntry>().single.key,
      const LibraryKey('source.a', 'title'),
    );
    final id = results.whereType<String>().single;
    final row = (await f.library.get(id))!;
    await expectLater(
      f.database.customStatement('UPDATE library_entries SET bookmark_id=NULL WHERE id=?', [id]),
      throwsException,
    );
    await expectLater(
      f.database.customStatement("UPDATE library_entries SET bookmark_id='missing' WHERE id=?", [
        id,
      ]),
      throwsException,
    );
    await expectLater(
      f.database.customStatement('UPDATE library_user_state SET rating=1.5 WHERE entry_id=?', [id]),
      throwsException,
    );
    await expectLater(
      f.database.customStatement('UPDATE library_user_state SET rating=11 WHERE entry_id=?', [id]),
      throwsException,
    );
    await expectLater(
      f.database.customStatement("INSERT INTO library_user_state(entry_id) VALUES('absent')"),
      throwsException,
    );
    await expectLater(
      f.database.customStatement(
        "INSERT INTO library_overrides(entry_id,field,value) VALUES(?,'cover','{}')",
        [id],
      ),
      throwsException,
    );
    await expectLater(
      f.database.customStatement(
        "INSERT INTO library_overrides(entry_id,field,value) VALUES(?,'cover','{\"kind\":\"asset\",\"assetId\":\"missing\"}')",
        [id],
      ),
      throwsException,
    );
    await expectLater(
      f.database.customStatement(
        'INSERT INTO library_entries SELECT ?,plugin_id,title_id,binding_revision,snapshot_id,bookmark_id,revision,created_at,updated_at FROM library_entries WHERE id=?',
        [newLibraryId(), id],
      ),
      throwsException,
    );
    await expectLater(
      f.database.customStatement('DELETE FROM library_snapshots WHERE id=?', [row.snapshot.id]),
      throwsException,
    );
    expect(await f.count('library_entries'), 1);
  });

  test('batch refs execute zero, one and bounded chunk SQL instead of N+1', () async {
    final id = await f.add();
    await f.library.edits.note(id, 'overlay');
    f.trace.selects.clear();
    expect(await f.library.refs([]), isEmpty);
    expect(f.trace.selects, isEmpty);
    const key = LibraryKey('source.a', 'title');
    final result = await f.library.refs([key, key, const LibraryKey('missing', 'title')]);
    expect(result.keys, [key]);
    expect(result[key]!.userState.note, 'overlay');
    expect(f.trace.selects.length, 1);
    f.trace.selects.clear();
    await f.library.refs([key, for (var i = 0; i < 1200; i++) LibraryKey('missing', '$i')]);
    expect(f.trace.selects.length, 4);
    expect(f.sources.calls, 1);
  });

  test(
    'transfer preserves every override and state; occupied and failed targets are untouched',
    () async {
      final id = await f.add();
      await f.library.edits.note(id, 'kept');
      await f.library.edits.readUrl(id, 'https://old-source/ keep ');
      await f.library.edits.chapter(id, 'chapter x');
      await f.library.edits.volume(id, 'volume y');
      await f.library.edits.favorite(id, true);
      await f.library.edits.rating(id, 4);
      for (final field in LibraryField.values) {
        if (field == LibraryField.cover) {
          await f.library.edits.metadata(
            id,
            LibraryField.cover,
            LibraryOverride.replace(UrlLibraryCover(Uri.parse('https://personal/cover'))),
          );
        } else {
          final value = field.sourceValue((await f.library.get(id))!.snapshot.details)!;
          await f.library.edits.metadata(id, field, LibraryOverride.replace(value));
        }
      }
      final before = (await f.library.get(id))!;
      const target = LibraryKey('source.b', 'different');
      final occupied = await f.add(target);
      await expectLater(f.library.transfer(id, target), throwsA(failure));
      expect((await f.library.get(id))!.key, before.key);
      expect((await f.library.get(occupied))!.key, target);
      await f.library.remove(occupied);
      f.trace.failOn = SqlBoundary.replaceBinding;
      await expectLater(f.library.transfer(id, target), throwsStateError);
      expect((await f.library.get(id))!.snapshot.id, before.snapshot.id);
      f.sources.label = 'Destination';
      await f.library.transfer(id, target);
      final after = (await f.library.get(id))!;
      expect(after.id, before.id);
      expect(after.key, target);
      expect(
        after.snapshot.details.preview.title.resolve(FixtureSources.locale),
        'Destination different',
      );
      expect(after.userState.bookmarkId, before.userState.bookmarkId);
      expect(after.userState.note, 'kept');
      expect(after.userState.readUrl, 'https://old-source/ keep ');
      expect(after.userState.chapter, 'chapter x');
      expect(after.userState.volume, 'volume y');
      expect(after.userState.isFavorite, isTrue);
      expect(after.userState.rating, 4);
      for (final field in LibraryField.values) {
        expect(
          _metadataValue(after.metadata.value(field)),
          _metadataValue(before.metadata.value(field)),
        );
      }
      expect(await f.count('library_snapshots'), 1);
    },
  );

  test('refresh cannot overwrite transfer or resurrect removed membership', () async {
    final id = await f.add();
    var barrier = Barrier();
    f.sources.request = (key) async {
      final value = f.sources.success(key);
      await barrier.hold();
      return value;
    };
    final stale = f.library.refresh(id);
    await barrier.reached.future;
    f.sources.request = null;
    await f.library.transfer(id, const LibraryKey('b', 'target'));
    barrier.release.complete();
    await expectLater(stale, throwsA(failure));
    expect((await f.library.get(id))!.key, const LibraryKey('b', 'target'));
    barrier = Barrier();
    f.sources.request = (key) async {
      final value = f.sources.success(key);
      await barrier.hold();
      return value;
    };
    final removed = f.library.refresh(id);
    await barrier.reached.future;
    await f.library.remove(id);
    barrier.release.complete();
    await expectLater(removed, throwsA(failure));
    expect(await f.count('library_entries'), 0);
    expect(await f.count('library_snapshots'), 0);
  });

  test(
    'acknowledged cancellation before publication and during commit has real durable outcome',
    () async {
      final barrier = Barrier();
      f.sources.request = (key) async {
        await barrier.hold();
        return f.sources.success(key);
      };
      final cancelled = PluginCancellationController();
      final adding = f.library.add(
        const LibraryKey('a', 'cancel'),
        bookmarkId: BuiltinBookmark.reading.id,
        cancellation: cancelled.token,
      );
      await barrier.reached.future;
      cancelled.cancel();
      barrier.release.complete();
      await expectLater(adding, throwsA(failure));
      expect(await f.count('library_entries'), 0);
      f.sources.request = null;
      final committing = Barrier();
      f.trace.commitBarrier = committing;
      final lateCancellation = PluginCancellationController();
      final durable = f.library.add(
        const LibraryKey('a', 'committed'),
        bookmarkId: BuiltinBookmark.reading.id,
        cancellation: lateCancellation.token,
      );
      await committing.reached.future;
      lateCancellation.cancel();
      committing.release.complete();
      final id = await durable;
      await f.close();
      await f.reopen();
      expect((await f.library.get(id))!.key, const LibraryKey('a', 'committed'));
      final transferBarrier = Barrier();
      f.sources.request = (key) async {
        await transferBarrier.hold();
        return f.sources.success(key);
      };
      final transferCancellation = PluginCancellationController();
      final transfer = f.library.transfer(
        id,
        const LibraryKey('b', 'cancel'),
        cancellation: transferCancellation.token,
      );
      await transferBarrier.reached.future;
      transferCancellation.cancel();
      transferBarrier.release.complete();
      await expectLater(transfer, throwsA(failure));
      expect((await f.library.get(id))!.key, const LibraryKey('a', 'committed'));
    },
  );

  test('cancellation inside SQL work rolls back before native commit handoff', () async {
    final id = await f.add();
    final initial = (await f.library.get(id))!;
    final noteBarrier = Barrier();
    final noteCancellation = PluginCancellationController();
    f.trace.holdOn = SqlBoundary.editState;
    f.trace.statementBarrier = noteBarrier;
    final note = f.library.edits.note(id, 'must roll back', cancellation: noteCancellation.token);
    await noteBarrier.reached.future;
    noteCancellation.cancel();
    noteBarrier.release.complete();
    await expectLater(note, throwsA(failure));
    expect((await f.library.get(id))!.userState.note, '');
    expect((await f.library.get(id))!.revision, initial.revision);
    final transferBarrier = Barrier();
    final transferCancellation = PluginCancellationController();
    f.trace.holdOn = SqlBoundary.replaceBinding;
    f.trace.statementBarrier = transferBarrier;
    final transfer = f.library.transfer(
      id,
      const LibraryKey('b', 'rolled-back'),
      cancellation: transferCancellation.token,
    );
    await transferBarrier.reached.future;
    transferCancellation.cancel();
    transferBarrier.release.complete();
    await expectLater(transfer, throwsA(failure));
    expect((await f.library.get(id))!.snapshot.id, initial.snapshot.id);
    expect(await f.count('library_snapshots'), 1);
    final input = File('assets/images/404_placeholder.png');
    final oldAsset = await f.library.assets.importCover(id, input);
    final assetBarrier = Barrier();
    final assetCancellation = PluginCancellationController();
    f.trace.holdOn = SqlBoundary.publishAsset;
    f.trace.statementBarrier = assetBarrier;
    final imported = f.library.assets.importCover(id, input, cancellation: assetCancellation.token);
    await assetBarrier.reached.future;
    assetCancellation.cancel();
    assetBarrier.release.complete();
    await expectLater(imported, throwsA(failure));
    expect(
      ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId,
      oldAsset,
    );
    expect(await f.count('library_assets'), 1);
    expect(await f.count('library_asset_operations'), 0);
    expect((await f.assetDirectory.list().toList()).length, 1);
    final dirty = await f.database
        .customSelect(
          "SELECT revision FROM library_changes WHERE entity_kind='entry' AND entity_id=?",
          variables: [Variable<String>(id)],
        )
        .getSingle();
    expect(dirty.read<int>('revision'), (await f.library.get(id))!.revision);
  });

  test(
    'assets are immutable copied validated, transaction-safe and reference-aware across recovery',
    () async {
      final id = await f.add();
      final input = await File('assets/images/404_placeholder.png')
          .copy('${f.directory.path}/picked');
      final originalBytes = await input.readAsBytes();
      final first = await f.library.assets.importCover(id, input);
      final firstFile = await f.library.assets.resolve(first);
      await input.delete();
      expect(await firstFile.readAsBytes(), originalBytes);
      final secondInput = await File('assets/images/404_placeholder.png')
          .copy('${f.directory.path}/picked-again');
      final second = await f.library.assets.importCover(id, secondInput);
      expect(second, isNot(first));
      expect(await firstFile.readAsBytes(), originalBytes);
      await f.database.customStatement(
        'INSERT INTO library_asset_retentions(owner,asset_id) VALUES(?,?)',
        ['pending-sync', first],
      );
      await f.library.assets.collect();
      expect(firstFile.existsSync(), isTrue);
      await f.database.customStatement(
        "DELETE FROM library_asset_retentions WHERE owner='pending-sync'",
      );
      await f.library.assets.collect();
      expect(firstFile.existsSync(), isFalse);
      f.trace.failOn = SqlBoundary.publishAsset;
      await expectLater(f.library.assets.importCover(id, secondInput), throwsStateError);
      expect(
        ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover)
            .assetId,
        second,
      );
      expect(await f.count('library_asset_operations'), 0);
      final invalid = File('${f.directory.path}/invalid');
      await invalid.writeAsString('not an image');
      await expectLater(f.library.assets.importCover(id, invalid), throwsA(failure));
      final oversized = File('${f.directory.path}/large');
      final handle = await oversized.open(mode: FileMode.write);
      await handle.truncate(LibraryAssets.maxBytes + 1);
      await handle.close();
      await expectLater(f.library.assets.importCover(id, oversized), throwsA(failure));
      final malformed = File('${f.directory.path}/malformed.png');
      await malformed.writeAsBytes(const [137, 80, 78, 71, 13, 10, 26, 10]);
      await expectLater(
        f.library.assets.importCover(id, malformed),
        throwsA(isA<LibraryImageInvalid>()),
      );
      await expectLater(
        f.library.assets.importCover(id, File('${f.directory.path}/missing-input')),
        throwsA(
          isA<LibraryStorageFailure>().having(
            (error) => error.cause,
            'filesystem cause',
            isA<FileSystemException>(),
          ),
        ),
      );
      expect(await f.count('library_asset_operations'), 0);
      expect(
        ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover)
            .assetId,
        second,
      );
      // Simulated process interruption: marker and published file durable, DB binding absent.
      final interrupted = newLibraryId();
      await f.database.customStatement(
        'INSERT INTO library_asset_operations(asset_id,started_at) VALUES(?,?)',
        [interrupted, DateTime.now().toUtc().toIso8601String()],
      );
      final orphan = await secondInput.copy('${f.directory.path}/assets/$interrupted.image');
      await f.close();
      await f.reopen();
      expect(orphan.existsSync(), isFalse);
      expect(await f.count('library_asset_operations'), 0);
      expect((await f.library.assets.resolve(second)).existsSync(), isTrue);
      await f.library.transfer(id, const LibraryKey('b', 'moved'));
      expect(
        ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover)
            .assetId,
        second,
      );
      await f.library.edits.metadata(
        id,
        LibraryField.cover,
        const LibraryOverride<LibraryCover>.inherit(),
      );
      await f.library.assets.collect();
      expect(await f.count('library_assets'), 0);
      expect(
        (await f.library.get(id))!.metadata.value(LibraryField.cover),
        isA<SourceLibraryCover>(),
      );
    },
  );

  test('snapshot persistent owners delay GC but tombstones do not retain payloads', () async {
    final id = await f.add();
    final snapshot = (await f.library.get(id))!.snapshot.id;
    await f.database.customStatement(
      'INSERT INTO library_snapshot_retentions(owner,snapshot_id) VALUES(?,?)',
      ['pending', snapshot],
    );
    await f.library.refresh(id);
    expect(await f.count('library_snapshots'), 2);
    await f.library.remove(id);
    expect(await f.count('library_snapshots'), 1);
    await f.database.customStatement('DELETE FROM library_snapshot_retentions');
    await f.library.assets.collect();
    expect(await f.count('library_snapshots'), 0);
  });

  test('bookmark deletion versus admitted add and shutdown drains source work', () async {
    final custom = await f.library.bookmarks.create(
      name: 'temporary',
      argb: 0,
      iconKey: BookmarkIcon.book,
      order: 0,
    );
    final barrier = Barrier();
    f.sources.request = (key) async {
      await barrier.hold();
      return f.sources.success(key);
    };
    final adding = f.library.add(const LibraryKey('a', 'race'), bookmarkId: custom);
    await barrier.reached.future;
    await f.library.bookmarks.remove(custom);
    var disposed = false;
    final disposal = f.library.dispose().then((_) {
      disposed = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(disposed, isFalse);
    barrier.release.complete();
    await expectLater(adding, throwsException);
    await disposal;
    expect(await f.count('library_entries'), 0);
    expect(await f.count('library_snapshots'), 0);
    await expectLater(f.library.getAll(), throwsStateError);
  });

  test('asset validation precedes ready publication and GC cannot overtake an import', () async {
    final id = await f.add();
    final input = File('assets/images/404_placeholder.png');
    final previous = await f.library.assets.importCover(id, input);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final picture = recorder.endRecording();
    final image = await picture.toImage(LibraryAssets.maxDimension + 1, 1);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    picture.dispose();
    final tooWide = File('${f.directory.path}/wide.png');
    await tooWide.writeAsBytes(png.buffer.asUint8List());
    await expectLater(
      f.library.assets.importCover(id, tooWide),
      throwsA(
        isA<LibraryImageDimensionsInvalid>().having(
          (error) => error.width,
          'intrinsic width',
          LibraryAssets.maxDimension + 1,
        ),
      ),
    );
    expect(await f.count('library_assets'), 1);
    final cancelled = PluginCancellationController();
    final preparing = Barrier();
    f.trace.holdOn = SqlBoundary.beginAsset;
    f.trace.statementBarrier = preparing;
    final precommit = f.library.assets.importCover(id, input, cancellation: cancelled.token);
    await preparing.reached.future;
    cancelled.cancel();
    preparing.release.complete();
    await expectLater(precommit, throwsA(failure));
    expect(await f.count('library_asset_operations'), 0);
    expect(
      ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId,
      previous,
    );
    final publishing = Barrier();
    f.trace.commitBarrier = publishing;
    final duringCommit = PluginCancellationController();
    final committed = f.library.assets.importCover(id, input, cancellation: duringCommit.token);
    await publishing.reached.future;
    var collected = false;
    final collection = f.library.assets.collect().then((_) {
      collected = true;
    });
    duringCommit.cancel();
    expect(collected, isFalse);
    publishing.release.complete();
    final replacement = await committed;
    await collection;
    expect((await f.library.assets.resolve(replacement)).existsSync(), isTrue);
    expect(await f.count('library_assets'), 1);
    expect(
      ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId,
      replacement,
    );
  });

  test('two transfers and an add cannot occupy the same logical target', () async {
    final first = await f.add();
    final second = await f.add(const LibraryKey('a', 'other'));
    const destination = LibraryKey('b', 'shared');
    final outcomes = await Future.wait([
      f.library.transfer(first, destination).then<Object>((_) => first, onError: (Object e) => e),
      f.library.transfer(second, destination).then<Object>((_) => second, onError: (Object e) => e),
      f.library
          .add(destination, bookmarkId: BuiltinBookmark.completed.id)
          .then<Object>((v) => v, onError: (Object e) => e),
    ]);
    expect(outcomes.whereType<String>().length, 1);
    expect(outcomes.whereType<LibraryFailure>().length, 2);
    expect((await f.library.refs([destination])).length, 1);
    expect(await f.count('library_snapshots'), await f.count('library_entries'));
  });

  test(
    'public metadata and cover writes roll back together and notify only committed revisions',
    () async {
      final id = await f.add();
      final input = File('assets/images/404_placeholder.png');
      final oldAsset = await f.library.assets.importCover(id, input);
      final initial = (await f.library.get(id))!;
      final emissions = <LibraryEntry>[];
      final firstEmission = Completer<void>();
      final watchDone = Completer<void>();
      final subscription = f.library.watch().listen((entries) {
        emissions.add(entries.single);
        if (!firstEmission.isCompleted) firstEmission.complete();
      }, onDone: watchDone.complete);
      try {
        await firstEmission.future;
        f.trace.failOn = SqlBoundary.advanceRevision;
        await expectLater(
          f.library.edits.metadata(
            id,
            LibraryField.title,
            LibraryOverride.replace(FixtureSources.text('not committed')),
          ),
          throwsStateError,
        );
        var entry = (await f.library.get(id))!;
        expect(entry.metadata.override(LibraryField.title).isInherited, isTrue);
        expect(entry.revision, initial.revision);
        f.trace.failOn = SqlBoundary.advanceRevision;
        await expectLater(f.library.assets.importCover(id, input), throwsStateError);
        entry = (await f.library.get(id))!;
        expect((entry.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId, oldAsset);
        expect(entry.revision, initial.revision);
        expect(await f.count('library_assets'), 1);
        expect(await f.count('library_asset_operations'), 0);
        expect((await f.assetDirectory.list().toList()).length, 1);
        final unchangedDirty = await f.database
            .customSelect(
              "SELECT revision FROM library_changes WHERE entity_kind='entry' AND entity_id=?",
              variables: [Variable<String>(id)],
            )
            .getSingle();
        expect(unchangedDirty.read<int>('revision'), initial.revision);
        await f.library.edits.metadata(
          id,
          LibraryField.title,
          LibraryOverride.replace(FixtureSources.text('committed')),
        );
        entry = (await f.library.get(id))!;
        expect(entry.revision, initial.revision + 1);
        final committedDirty = await f.database
            .customSelect(
              "SELECT revision FROM library_changes WHERE entity_kind='entry' AND entity_id=?",
              variables: [Variable<String>(id)],
            )
            .getSingle();
        expect(committedDirty.read<int>('revision'), entry.revision);
        await f.library.dispose();
        await watchDone.future;
        expect(emissions.map((value) => value.revision), [initial.revision, initial.revision + 1]);
        expect(emissions.first.metadata.override(LibraryField.title).isInherited, isTrue);
        expect(
          emissions.last.metadata.value(LibraryField.title)!.resolve(FixtureSources.locale),
          'committed',
        );
      } finally {
        await subscription.cancel();
      }
    },
  );

  test('consumer registry enumeration cannot corrupt snapshot or edit policy', () async {
    final fields = LibraryField.values;
    expect(() => fields.remove(LibraryField.alternativeTitles), throwsUnsupportedError);
    expect(fields.clear, throwsUnsupportedError);
    expect(() => fields.add(LibraryField.title), throwsUnsupportedError);
    expect(() => fields[0] = LibraryField.authors, throwsUnsupportedError);
    final selection = fields.where((field) => field.canClear).toList()..clear();
    expect(selection, isEmpty);
    expect(fields.length, 13);
    final id = await f.add();
    await f.library.edits.metadata(
      id,
      LibraryField.alternativeTitles,
      const LibraryOverride<List<String>>.replace([]),
    );
    await f.library.refresh(id);
    await f.close();
    await f.reopen();
    final entry = (await f.library.get(id))!;
    expect(entry.snapshot.details.altNames, ['Source alternative', '星の別名', 'Другое имя']);
    expect(entry.metadata.value(LibraryField.alternativeTitles), isEmpty);
    expect(entry.metadata.override(LibraryField.alternativeTitles).isInherited, isFalse);
    expect(entry.metadata.value(LibraryField.alternativeTitles)!.clear, throwsUnsupportedError);
  });

  test(
    'native joined watches observe dependent commits, rollback, cancellation and disposal',
    () async {
      final id = await f.add();
      final iterator = StreamIterator(f.library.watch());
      Future<LibraryEntry> nextEntry() async {
        expect(await iterator.moveNext().timeout(const Duration(seconds: 10)), isTrue);
        return iterator.current.single;
      }

      final initial = await nextEntry();
      try {
        f.sources.label = 'Native snapshot';
        final source = f.sources.success(initial.key);
        LibrarySnapshot snapshot(String label) {
          f.sources.label = label;
          final value = f.sources.success(initial.key);
          return LibrarySnapshot(
            id: initial.snapshot.id,
            details: value.value,
            environment: value.environment,
            fetchedAt: DateTime.utc(2030),
          );
        }

        await (f.database.update(
          f.database.librarySnapshotsTable,
        )..where((row) => row.id.equals(initial.snapshot.id))).write(
          LibrarySnapshotsTableCompanion(
            payload: Value(
              SnapshotCodec.encode(
                LibrarySnapshot(
                  id: initial.snapshot.id,
                  details: source.value,
                  environment: source.environment,
                  fetchedAt: DateTime.utc(2030),
                ),
              ),
            ),
          ),
        );
        expect(
          (await nextEntry()).snapshot.details.preview.title.resolve(FixtureSources.locale),
          'Native snapshot title',
        );
        await (f.database.update(f.database.libraryUserStateTable)
              ..where((row) => row.entryId.equals(id)))
            .write(const LibraryUserStateTableCompanion(note: Value('dependent note')));
        expect((await nextEntry()).userState.note, 'dependent note');
        await f.database
            .into(f.database.libraryOverridesTable)
            .insert(
              LibraryOverridesTableCompanion.insert(
                entryId: id,
                field: LibraryField.authors.key,
                value: '[]',
              ),
            );
        expect((await nextEntry()).metadata.value(LibraryField.authors), isEmpty);
        await (f.database.update(f.database.libraryEntriesTable)..where((row) => row.id.equals(id)))
            .write(LibraryEntriesTableCompanion(bookmarkId: Value(BuiltinBookmark.completed.id)));
        expect((await nextEntry()).userState.bookmarkId, BuiltinBookmark.completed.id);
        await expectLater(
          f.database.transaction(() async {
            await (f.database.update(f.database.libraryUserStateTable)
                  ..where((row) => row.entryId.equals(id)))
                .write(const LibraryUserStateTableCompanion(note: Value('must roll back')));
            await (f.database.delete(
              f.database.libraryOverridesTable,
            )..where((row) => row.entryId.equals(id))).go();
            throw StateError('Injected transaction rollback');
          }),
          throwsStateError,
        );
        await f.database.transaction(() async {
          await (f.database.update(f.database.libraryUserStateTable)
                ..where((row) => row.entryId.equals(id)))
              .write(const LibraryUserStateTableCompanion(note: Value('atomic note')));
          await (f.database.update(
            f.database.librarySnapshotsTable,
          )..where((row) => row.id.equals(initial.snapshot.id))).write(
            LibrarySnapshotsTableCompanion(
              payload: Value(SnapshotCodec.encode(snapshot('Atomic snapshot'))),
            ),
          );
          await (f.database.delete(
            f.database.libraryOverridesTable,
          )..where((row) => row.entryId.equals(id))).go();
          await (f.database.update(
            f.database.libraryEntriesTable,
          )..where((row) => row.id.equals(id))).write(
            LibraryEntriesTableCompanion(
              revision: Value(initial.revision + 1),
              updatedAt: Value(DateTime.now().toUtc()),
            ),
          );
        });
        final coherent = await nextEntry();
        expect(coherent.userState.note, 'atomic note');
        expect(
          coherent.snapshot.details.preview.title.resolve(FixtureSources.locale),
          'Atomic snapshot title',
        );
        expect(coherent.metadata.value(LibraryField.authors), ['Author']);
        expect(coherent.revision, initial.revision + 1);
      } finally {
        await iterator.cancel();
      }
      final dictionary = StreamIterator(f.library.bookmarks.watch());
      try {
        expect(await dictionary.moveNext(), isTrue);
        await (f.database.update(f.database.libraryBookmarksTable)
              ..where((row) => row.id.equals(BuiltinBookmark.reading.id)))
            .write(const LibraryBookmarksTableCompanion(argb: Value(0x12345678)));
        expect(await dictionary.moveNext().timeout(const Duration(seconds: 10)), isTrue);
        expect(
          dictionary.current.singleWhere((row) => row.id == BuiltinBookmark.reading.id).argb,
          0x12345678,
        );
      } finally {
        await dictionary.cancel();
      }
      f.trace.selects.clear();
      await (f.database.update(f.database.libraryUserStateTable)
            ..where((row) => row.entryId.equals(id)))
          .write(const LibraryUserStateTableCompanion(volume: Value('after cancellation')));
      expect((await f.library.get(id))!.userState.volume, 'after cancellation');
      expect(f.trace.selects.length, 1);
      final initialAgain = Completer<void>();
      final watchDone = Completer<void>();
      final subscription = f.library.watch().listen((_) {
        if (!initialAgain.isCompleted) initialAgain.complete();
      }, onDone: watchDone.complete);
      await initialAgain.future;
      await f.library.dispose();
      await watchDone.future;
      await subscription.cancel();
      await expectLater(f.library.getAll(), throwsStateError);
      expect(f.sources.calls, 1);
    },
  );

  for (final dictionary in [false, true]) {
    test('disposal releases a paused ${dictionary ? 'bookmark' : 'entry'} watch', () async {
      await f.add();
      final first = Completer<void>();
      final done = Completer<void>();
      var emissions = 0;
      final Stream<Object> stream = dictionary ? f.library.bookmarks.watch() : f.library.watch();
      final subscription = stream.listen((_) {
        emissions++;
        if (!first.isCompleted) first.complete();
      }, onDone: done.complete);
      try {
        await first.future.timeout(const Duration(seconds: 10));
        subscription.pause();
        await f.library.dispose().timeout(const Duration(seconds: 10));
        expect(done.isCompleted, isFalse);
        expect(emissions, 1);
        subscription.resume();
        await done.future.timeout(const Duration(seconds: 10));
        expect(emissions, 1);
        expect(await f.library.watch().toList(), isEmpty);
        expect(await f.library.bookmarks.watch().toList(), isEmpty);
      } finally {
        await subscription.cancel();
      }
    });
  }

  for (final background in [false, true]) {
    test('SQLite failure rolls back personal edits (background: $background)', () async {
      if (background) {
        await f.close();
        f.database = AppDatabase(
          NativeDatabase.createBackgroundConnection(
            File('${f.directory.path}/app.sqlite'),
            setup: AppDatabase.nativeOptions.setup,
          ),
        );
        f.library = await openLibrary(
          database: f.database,
          sources: f.sources,
          files: LibraryImageFiles(f.assetDirectory),
        );
      }
      final id = await f.add();
      final before = (await f.library.get(id))!;
      await f.database.customStatement('''
        CREATE TRIGGER reject_library_note BEFORE UPDATE OF note ON library_user_state
        BEGIN SELECT RAISE(ABORT, 'Injected SQLite publication failure'); END
      ''');
      final cause = background
          ? isA<DriftRemoteException>().having(
              (error) => error.remoteCause,
              'remote SQLite cause',
              isA<SqliteException>(),
            )
          : isA<SqliteException>();
      await expectLater(
        f.library.edits.note(id, 'must roll back'),
        throwsA(
          isA<LibraryStorageFailure>().having((error) => error.cause, 'SQLite cause', cause),
        ),
      );
      final after = (await f.library.get(id))!;
      expect(after.userState.note, before.userState.note);
      expect(after.revision, before.revision);
      await f.database.customStatement('DROP TRIGGER reject_library_note');
      await f.library.edits.note(id, 'successful retry');
      expect((await f.library.get(id))!.userState.note, 'successful retry');
    });
  }

  test('filesystem publication failure preserves the old cover and reclaims preparation', () async {
    final id = await f.add();
    final input = File('assets/images/404_placeholder.png');
    final oldAsset = await f.library.assets.importCover(id, input);
    final oldBytes = await (await f.library.assets.resolve(oldAsset)).readAsBytes();
    await f.library.dispose();
    f.library = await openLibrary(
      database: f.database,
      sources: f.sources,
      files: _FailingPublishedFiles(f.assetDirectory),
    );
    await expectLater(
      f.library.assets.importCover(id, input),
      throwsA(
        isA<LibraryStorageFailure>().having(
          (error) => error.cause,
          'filesystem cause',
          isA<FileSystemException>(),
        ),
      ),
    );
    expect(
      ((await f.library.get(id))!.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId,
      oldAsset,
    );
    expect(await (await f.library.assets.resolve(oldAsset)).readAsBytes(), oldBytes);
    expect(await f.count('library_assets'), 1);
    expect(await f.count('library_asset_operations'), 0);
    expect((await f.assetDirectory.list().toList()).length, 1);
    final replacement = await f.library.assets.importCover(id, input);
    expect(replacement, isNot(oldAsset));
    await f.library.assets.collect();
    expect((await f.assetDirectory.list().toList()).length, 1);
    expect((await f.library.assets.resolve(replacement)).existsSync(), isTrue);
  });
}
