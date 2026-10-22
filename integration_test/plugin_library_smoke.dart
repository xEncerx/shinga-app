import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/data/database/app_database.dart'
    show
        AppDatabase,
        LibraryBookmarksTableCompanion,
        LibraryOverridesTableCompanion,
        LibraryUserStateTableCompanion;
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/data/library_image_files.dart';
import 'package:shinga/features/library/data/library_sources.dart';
import 'package:shinga/features/library/data/repositories/library_repository_impl.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/domain/library_sources.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Direct production-library smoke: real SQLite, files and interpreted plugins.
///
/// Only OS secure storage is replaced by an explicit Linux in-memory seam.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.environment['LIBRARY_CRASH_DIRECTORY'] case final String directory) {
    await _crashChild(Directory(directory));
    return;
  }
  final directory = await Directory.systemTemp.createTemp('library-smoke-');
  final secure = _SecureMemory();
  final locale = LocaleTag.tryParse('en')!;
  late PluginHostPersistence persistence;
  late PluginNetworkService network;
  late PluginSigningIdentity signing;
  late PluginApplication plugins;
  late AppDatabase database;
  late LibraryApplication library;
  final trace = _SqlCounter();
  var schemaExported = false;
  Future<void> open() async {
    persistence = PluginHostPersistence(
      directory: Directory('${directory.path}/plugins'),
      currentLocale: () => locale,
      secureStorage: secure,
    );
    network = PluginNetworkService();
    signing = PluginSigningIdentity(secureStorage: secure);
    plugins = await PluginApplication.open(
      persistence: persistence,
      network: network,
      signingIdentity: signing,
      currentLocale: () => locale,
      platform: 'windows',
    );
    database = AppDatabase(
      NativeDatabase(File('${directory.path}/app.sqlite')).interceptWith(trace),
    );
    library = await openLibrary(
      database: database,
      sources: CatalogLibrarySources(plugins.manager, plugins.catalog),
      files: LibraryImageFiles(Directory('${directory.path}/assets')),
    );
  }

  Future<void> close() async {
    await library.dispose();
    await database.close();
    if (!schemaExported) {
      if (Platform.environment['LIBRARY_SCHEMA_EXPORT_PATH'] case final String path) {
        if (File(path).existsSync()) throw StateError('Schema export target already exists');
        await File('${directory.path}/app.sqlite').copy(path);
        schemaExported = true;
      }
    }
    await plugins.dispose();
    await signing.dispose();
    await network.dispose();
    await persistence.dispose();
  }

  Future<InstalledPlugin> install(String id) async {
    final source = await File('integration_test/fixtures/library_source.dart.txt').readAsString();
    final project = await plugins.authoring.createProject(
      manifestText: jsonEncode({
        'manifestVersion': 1,
        'id': id,
        'name': 'Library fixture',
        'version': '1.0.0',
        'pluginApiVersion': 1,
        'entry': 'index.dart',
        'settings': [
          {
            'id': 'label',
            'type': 'text',
            'label': {'en': 'Label'},
            'defaultValue': id,
          },
          {
            'id': 'token',
            'type': 'secret',
            'label': {'en': 'Token'},
          },
        ],
      }),
      sourceText: source,
    );
    late List<int> exported;
    try {
      exported = await plugins.authoring.exportZip(project);
    } on PluginPreparationException catch (error) {
      throw StateError(
        'Preparation rejected: ${error.diagnostics.map((d) => '${d.code}: ${d.message}').join('; ')}',
      );
    }
    final candidate = await plugins.manager.openZip(exported).prepare();
    return await plugins.manager.install(
      candidate,
      grantedHosts: const [],
      acknowledgedWarnings: candidate.warnings.toSet(),
    );
  }

  await open();
  var opened = true;
  try {
    const firstId = 'dev.example.library.first';
    const secondId = 'dev.example.library.second';
    final first = await install(firstId);
    final second = await install(secondId);
    await plugins.catalog.getHome(first.reference);
    final search = plugins.catalog.openGlobalSearch('preview');
    await _settle(search);
    await search.close();
    await plugins.catalog.getTitle(SourceTitleReference(first.reference, 'preview'));
    _require(
      (await library.getAll()).isEmpty,
      'transient home/search/details do not persist membership',
    );
    final providerFailure = await plugins.catalog.getTitle(
      SourceTitleReference(first.reference, 'failure'),
    );
    _require(
      providerFailure is SourceFailure<CatalogTitleDetails> &&
          providerFailure.reason is SourceNotFound &&
          providerFailure.reason.diagnostic!.category == PluginErrorCategory.pluginException,
      'interpreted provider not-found preserves typed cause and category',
    );
    final failedAdd = await _reject(
      () =>
          library.add(const LibraryKey(firstId, 'failure'), bookmarkId: BuiltinBookmark.reading.id),
      'provider failure must reject add',
    );
    _require(
      failedAdd is LibrarySourceFailure &&
          failedAdd.cause is SourceNotFound &&
          (await library.getAll()).isEmpty,
      'failed add preserves structured source cause and publishes no membership',
    );
    var inputRejected = false;
    try {
      await plugins.catalog.openGlobalSearch(' ').close();
    } on SearchInputInvalid {
      inputRejected = true;
    }
    _require(inputRejected, 'invalid caller search input has a typed rejection');
    final local = plugins.catalog.openLocalSearch(
      first.reference,
      CatalogSearchInput(values: const {'unknown': CatalogTextValue('value')}),
    );
    try {
      await _settle(local);
      final reason = local.states.single.failure!.reason;
      _require(
        reason is SearchSelectionRejected &&
            reason.cause is SearchUnknownField &&
            (reason.cause as SearchUnknownField).fieldId == 'unknown',
        'trusted schema acquisition rejects selections with typed field context',
      );
    } finally {
      await local.close();
    }
    await _proveTypedEditor(plugins);
    final id = await library.add(
      const LibraryKey(firstId, 'title'),
      bookmarkId: BuiltinBookmark.reading.id,
    );
    _require(
      (await library.get(id))!.snapshot.details.views == 123,
      'full interpreted details snapshot',
    );
    _require(
      jsonEncode((await library.get(id))!.snapshot.details.altNames) ==
          jsonEncode([firstId, '星の別名', 'Другое имя']),
      'interpreted mixed-script ordered aliases reach SQLite snapshot',
    );
    const personalAliases = ['My alias', '私の別名', 'Личное имя'];
    await library.edits.metadata(
      id,
      LibraryField.alternativeTitles,
      const LibraryOverride.replace(personalAliases),
    );
    await library.edits.note(id, 'kept note');
    await library.edits.favorite(id, true);
    await library.edits.rating(id, 9);
    await library.edits.chapter(id, 'chapter special');
    await library.edits.volume(id, 'volume alpha');
    await library.edits.readUrl(id, 'https://old.example/read/ preserved ');
    await library.edits.metadata(
      id,
      LibraryField.title,
      LibraryOverride.replace(LocalizedText({locale: 'My title'})),
    );
    await library.edits.metadata(
      id,
      LibraryField.authors,
      const LibraryOverride.replace(<String>[]),
    );
    await library.edits.metadata(
      id,
      LibraryField.description,
      const LibraryOverride<LocalizedText>.clear(),
    );
    final input = await File('assets/images/404_placeholder.png')
        .copy('${directory.path}/picked.png');
    final asset = await library.assets.importCover(id, input);
    final bytes = await (await library.assets.resolve(asset)).readAsBytes();
    await input.delete();
    var settings = await plugins.manager.readSettings(first.reference);
    settings = await plugins.manager.patchSettings(
      first.reference,
      expectedRevision: settings.revision,
      changes: const [
        SetPluginSetting('label', 'Refreshed source'),
        ReplacePluginSecret('token', 'private old installation'),
      ],
    );
    await library.refresh(id);
    var entry = (await library.get(id))!;
    _require(
      entry.snapshot.details.preview.title.resolve(locale) == 'Refreshed source' &&
          entry.metadata.value(LibraryField.title)!.resolve(locale) == 'My title',
      'refresh updates source, preserves override',
    );
    _require(
      entry.userState.note == 'kept note' && entry.userState.rating == 9,
      'refresh preserves personal state',
    );
    _require(
      jsonEncode(entry.snapshot.details.altNames) ==
              jsonEncode(['Refreshed source', '星の別名', 'Другое имя']) &&
          jsonEncode(entry.metadata.value(LibraryField.alternativeTitles)) ==
              jsonEncode(personalAliases),
      'refresh updates flat source aliases and preserves mixed-script replacement',
    );
    trace.selects = 0;
    final refs = await library.refs([
      const LibraryKey(firstId, 'title'),
      const LibraryKey(firstId, 'title'),
      for (var i = 0; i < 800; i++) LibraryKey('missing', '$i'),
    ]);
    _require(
      refs.length == 1 && trace.selects == 3,
      'actual SQL batch: 801 distinct keys -> 3 SELECTs',
    );
    final beforeFailure = (await library.get(id))!;
    final failedTransfer = await _reject(
      () => library.transfer(id, const LibraryKey(secondId, 'failure')),
      'provider failure must reject transfer',
    );
    final afterFailure = (await library.get(id))!;
    _require(
      failedTransfer is LibrarySourceFailure &&
          failedTransfer.cause is SourceNotFound &&
          afterFailure.key == beforeFailure.key &&
          afterFailure.snapshot.id == beforeFailure.snapshot.id &&
          afterFailure.revision == beforeFailure.revision &&
          afterFailure.userState.note == 'kept note',
      'typed failed transfer leaves membership, snapshot and personal state untouched',
    );
    await plugins.manager.setEnabled(first.reference, enabled: false);
    _require((await library.get(id))!.userState.note == 'kept note', 'disabled source local read');
    final disabled = await _reject(
      () => library.refresh(id),
      'disabled source refresh preserves snapshot',
    );
    _require(
      disabled is LibrarySourceFailure &&
          disabled.cause is SourceDisabled &&
          (await library.get(id))!.revision == beforeFailure.revision,
      'typed failed refresh retains source availability and committed state',
    );
    await plugins.manager.setEnabled(first.reference, enabled: true);
    await plugins.manager.uninstall(first.reference);
    _require(
      (await library.get(id))!.key == const LibraryKey(firstId, 'title'),
      'uninstall preserves membership and snapshot',
    );
    final reinstalled = await install(firstId);
    _require(
      reinstalled.reference.installationId != first.reference.installationId,
      'same logical plugin has new installation',
    );
    final freshSettings = await plugins.manager.readSettings(reinstalled.reference);
    _require(
      freshSettings.secretsPresent.isEmpty && freshSettings.values['label'] == firstId,
      'reinstall has no inherited secret or settings',
    );
    await library.refresh(id);
    entry = (await library.get(id))!;
    _require(
      entry.snapshot.environment.source == reinstalled.reference &&
          entry.snapshot.details.description!.resolve(locale) == 'fresh installation',
      'automatic reinstall refresh has no inherited private storage',
    );
    final stale = await plugins.catalog.getTitle(SourceTitleReference(first.reference, 'title'));
    _require(
      stale is SourceFailure<CatalogTitleDetails> && stale.reason is SourceStaleInstallation,
      'old executable handle stays invalid with typed identity failure',
    );
    stdout
      ..writeln(
        'PASS transient/add/edit/refresh/batch/disable/uninstall/reinstall/private-state-isolation',
      )
      ..writeln('PASS typed-errors source/library/selection/unchanged-failed-state');
    await library.transfer(id, const LibraryKey(secondId, 'target'));
    entry = (await library.get(id))!;
    _require(
      entry.id == id && entry.snapshot.details.preview.title.resolve(locale) == secondId,
      'transfer replaces complete source metadata',
    );
    _require(
      entry.userState.note == 'kept note' &&
          entry.userState.isFavorite &&
          entry.userState.chapter == 'chapter special' &&
          entry.userState.volume == 'volume alpha' &&
          entry.userState.readUrl == 'https://old.example/read/ preserved ',
      'transfer preserves state verbatim',
    );
    _require(
      (entry.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId == asset &&
          entry.metadata.value(LibraryField.authors)!.isEmpty &&
          entry.metadata.value(LibraryField.description) == null,
      'transfer preserves cover, empty replacement and clear',
    );
    _require(
      jsonEncode(entry.snapshot.details.altNames) == jsonEncode([secondId, '星の別名', 'Другое имя']) &&
          jsonEncode(entry.metadata.value(LibraryField.alternativeTitles)) ==
              jsonEncode(personalAliases),
      'transfer replaces source aliases and preserves ordered replacement',
    );
    await plugins.manager.uninstall(reinstalled.reference);
    await plugins.manager.uninstall(second.reference);
    await _proveNativeWatches(library, database, id);
    await close();
    opened = false;
    // Abrupt subprocess termination after file publication, before DB binding.
    final child = await Process.start(
      Platform.resolvedExecutable,
      [
        '--disable-vm-service',
        '--non-interactive',
        '--flutter-assets-dir=build/flutter_assets',
        'build/flutter_assets/kernel_blob.bin',
      ],
      environment: {'LIBRARY_CRASH_DIRECTORY': directory.path, 'LIBRARY_CRASH_ENTRY': id},
    );
    final ready = Completer<void>();
    final output = <String>[];
    final subscription = child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          output.add(line);
          if (line == 'LIBRARY_FILE_PUBLISHED_BEFORE_DB' && !ready.isCompleted) ready.complete();
        });
    final errors = child.stderr.transform(utf8.decoder).join();
    final childExit = child.exitCode;
    unawaited(
      childExit.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(
            StateError(
              'Crash child exited before admission: $code ${Platform.resolvedExecutable} $output',
            ),
          );
        }
      }),
    );
    try {
      await ready.future.timeout(const Duration(seconds: 30));
      _require(child.kill(ProcessSignal.sigkill), 'kill acknowledged admitted crash process');
      final code = await childExit;
      _require(
        code == -ProcessSignal.sigkill.signalNumber,
        'actual SIGKILL termination: $code ${await errors}',
      );
      stdout.writeln(
        'PASS crash-boundary=LIBRARY_FILE_PUBLISHED_BEFORE_DB acknowledged=true '
        'pid=${child.pid} signal=SIGKILL exit=$code',
      );
    } finally {
      child.kill(ProcessSignal.sigkill);
      await childExit;
      await subscription.cancel();
      await errors;
    }
    await open();
    opened = true;
    _require(plugins.manager.installed.isEmpty, 'reopen is source-offline');
    entry = (await library.get(id))!;
    _require(
      entry.metadata.value(LibraryField.title)!.resolve(locale) == 'My title' &&
          entry.userState.note == 'kept note',
      'offline reopen reads durable effective projection',
    );
    _require(
      jsonEncode(entry.snapshot.details.altNames) == jsonEncode([secondId, '星の別名', 'Другое имя']) &&
          jsonEncode(entry.metadata.value(LibraryField.alternativeTitles)) ==
              jsonEncode(personalAliases),
      'offline reopen preserves flat snapshot and mixed-script alias override',
    );
    _require(
      (entry.metadata.value(LibraryField.cover)! as AssetLibraryCover).assetId == asset,
      'crash recovery keeps previously committed cover',
    );
    final durableBytes = await (await library.assets.resolve(asset)).readAsBytes();
    _require(
      base64Encode(durableBytes) == base64Encode(bytes),
      'app-owned immutable bytes survive picker deletion and restart',
    );
    final files = await Directory('${directory.path}/assets').list().toList();
    _require(files.length == 1, 'crash recovery reclaims unfinished publication');
    _require(
      (await database
                  .customSelect('SELECT COUNT(*) AS n FROM library_asset_operations')
                  .getSingle())
              .read<int>('n') ==
          0,
      'crash operation marker recovered',
    );
    await library.remove(id);
    await library.assets.collect();
    _require(
      (await library.getAll()).isEmpty &&
          (await Directory('${directory.path}/assets').list().toList()).isEmpty,
      'remove and GC reclaim dependent data and local image',
    );
    _require(
      (await database.customSelect('SELECT COUNT(*) AS n FROM library_snapshots').getSingle())
              .read<int>('n') ==
          0,
      'tombstone retains no source snapshot',
    );
    stdout
      ..writeln('PASS transfer/reopen/offline-read/real-process-crash-recovery/remove/asset-GC')
      ..writeln('PASS flat-aliases interpreted/SQLite/refresh/transfer/offline-reopen')
      ..writeln(
        'SMOKE_OK library=production sqlite=real runtime=D4rt secure-storage=in-memory-seam',
      );
  } finally {
    if (opened) await close();
    await directory.delete(recursive: true);
  }
}

Future<void> _proveTypedEditor(PluginApplication plugins) async {
  final project = await plugins.authoring.createProject(
    manifestText: jsonEncode({
      'manifestVersion': 1,
      'id': 'dev.example.library.editor',
      'name': 'Typed editor fixture',
      'version': '1.0.0',
      'pluginApiVersion': 1,
      'entry': 'index.dart',
    }),
    sourceText: await File('integration_test/fixtures/library_source.dart.txt').readAsString(),
  );
  final editor = plugins.authoring.openEditor(project);
  final events = <PluginEditorEvent>[];
  final subscription = editor.events.listen(events.add);
  Future<PluginEditorEvent> run(PluginRunRequest request, {bool cancel = false}) async {
    events.clear();
    final revision = editor.snapshot.revision;
    final pending = editor.run(request);
    if (cancel) await editor.cancel();
    await pending;
    final terminals = events
        .where(
          (event) =>
              event is PluginEditorRunSucceeded ||
              event is PluginEditorRunFailed ||
              event is PluginEditorRunCancelled ||
              event is PluginEditorRunTimedOut,
        )
        .toList();
    _require(
      terminals.length == 1 &&
          terminals.single.revision == revision &&
          terminals.single.runId == events.whereType<PluginEditorRunStarted>().single.runId,
      'editor emits exactly one revision/run-correlated terminal outcome',
    );
    return terminals.single;
  }

  try {
    final missing = await run(const PluginRunTitle('failure'));
    _require(
      missing is PluginEditorRunFailed &&
          missing.reason is PluginEditorSourceFailure &&
          (missing.reason as PluginEditorSourceFailure).cause is SourceNotFound,
      'editor retains typed provider failure',
    );
    final badInput = await run(PluginRunSearch(CatalogSearchInput(query: ' ')));
    _require(
      badInput is PluginEditorRunFailed &&
          badInput.reason is PluginEditorSourceFailure &&
          (badInput.reason as PluginEditorSourceFailure).cause is SearchInputInvalid,
      'editor distinguishes invalid caller input from invalid provider results',
    );
    final invalid = await run(
      PluginRunSearch(
        CatalogSearchInput(values: const {'unknown': CatalogTextValue('value')}),
      ),
    );
    final selection =
        invalid is PluginEditorRunFailed && invalid.reason is PluginEditorSourceFailure
        ? (invalid.reason as PluginEditorSourceFailure).cause
        : null;
    _require(
      selection is SearchSelectionRejected &&
          selection.cause is SearchUnknownField &&
          (selection.cause as SearchUnknownField).fieldId == 'unknown',
      'editor retains typed schema selection context',
    );
    final unsupported = await run(const PluginRunInitialReadUrl('unsupported'));
    _require(
      unsupported is PluginEditorRunFailed && unsupported.reason is PluginEditorUnsupported,
      'editor keeps optional unsupported distinct from ordinary failure',
    );
    _require(
      await run(const PluginRunTitle('failure'), cancel: true) is PluginEditorRunCancelled,
      'editor uses explicit cancellation rather than provider diagnostic spelling',
    );
    await editor.update(manifestText: '{}');
    final preparation = await run(const PluginRunTitle('failure'));
    _require(
      preparation is PluginEditorRunFailed &&
          preparation.reason is PluginEditorPreparationFailure &&
          (preparation.reason as PluginEditorPreparationFailure).cause is PluginManifestRejected &&
          (preparation.reason as PluginEditorPreparationFailure).cause.diagnostics.isNotEmpty,
      'editor preserves typed preparation rejection and structural diagnostics',
    );
    stdout.writeln(
      'PASS typed-editor provider/selection/unsupported/cancel/preparation/correlation',
    );
  } finally {
    await editor.close();
    await subscription.cancel();
  }
}

Future<void> _proveNativeWatches(
  LibraryApplication library,
  AppDatabase database,
  String id,
) async {
  final entries = StreamIterator(library.watch());
  final bookmarks = StreamIterator(library.bookmarks.watch());
  Future<LibraryEntry> nextEntry() async {
    _require(
      await entries.moveNext().timeout(const Duration(seconds: 10)),
      'native entry watch remains active',
    );
    return entries.current.single;
  }

  try {
    await nextEntry();
    _require(await bookmarks.moveNext(), 'native bookmark initial projection');
    Future<void> write(String note, String authors) => database.transaction(() async {
      await (database.update(database.libraryUserStateTable)
            ..where((row) => row.entryId.equals(id)))
          .write(LibraryUserStateTableCompanion(note: Value(note)));
      await (database.update(database.libraryOverridesTable)
            ..where((row) => row.entryId.equals(id) & row.field.equals('authors')))
          .write(LibraryOverridesTableCompanion(value: Value(authors)));
    });
    await write('native committed note', '["Native watch author"]');
    final committed = await nextEntry();
    _require(
      committed.userState.note == 'native committed note' &&
          committed.metadata.value(LibraryField.authors)!.single == 'Native watch author',
      'native joined watch observes one coherent dependent-table commit',
    );
    const rollback = FormatException('Injected watch rollback');
    try {
      await database.transaction(() async {
        await write('must roll back', '["must roll back"]');
        throw rollback;
      });
    } on FormatException catch (error) {
      if (!identical(error, rollback)) rethrow;
    }
    final afterRollback = (await library.get(id))!;
    _require(
      afterRollback.userState.note == committed.userState.note &&
          afterRollback.metadata.value(LibraryField.authors)!.single == 'Native watch author',
      'failed transaction preserves committed dependent-table values',
    );
    await write('kept note', '[]');
    final restored = await nextEntry();
    _require(
      restored.userState.note == 'kept note' &&
          restored.metadata.value(LibraryField.authors)!.isEmpty,
      'native watch excludes rolled-back intermediate values',
    );
    final reading = bookmarks.current.singleWhere((row) => row.id == BuiltinBookmark.reading.id);
    await (database.update(database.libraryBookmarksTable)
          ..where((row) => row.id.equals(reading.id)))
        .write(const LibraryBookmarksTableCompanion(argb: Value(0x12345678)));
    _require(
      await bookmarks.moveNext().timeout(const Duration(seconds: 10)) &&
          bookmarks.current.singleWhere((row) => row.id == reading.id).argb == 0x12345678,
      'native bookmark watch observes direct typed persistence changes',
    );
    await (database.update(database.libraryBookmarksTable)
          ..where((row) => row.id.equals(reading.id)))
        .write(LibraryBookmarksTableCompanion(argb: Value(reading.argb)));
  } finally {
    await entries.cancel();
    await bookmarks.cancel();
  }
  final subscriptions = <StreamSubscription<Object>>[];
  final completions = <Completer<void>>[];
  try {
    for (final stream in [library.watch(), library.bookmarks.watch()]) {
      final first = Completer<void>();
      final done = Completer<void>();
      final subscription = stream.listen((_) {
        if (!first.isCompleted) first.complete();
      }, onDone: done.complete);
      subscriptions.add(subscription);
      completions.add(done);
      await first.future.timeout(const Duration(seconds: 10));
      subscription.pause();
    }
    await library.dispose().timeout(const Duration(seconds: 10));
    _require(
      completions.every((done) => !done.isCompleted),
      'service shutdown does not require paused downstream done delivery',
    );
    for (final subscription in subscriptions) {
      subscription.resume();
    }
    await Future.wait(completions.map((done) => done.future)).timeout(const Duration(seconds: 10));
    stdout.writeln(
      'PASS native-watch joined-commit/rollback/cancel/paused-entry+bookmark-disposal',
    );
  } finally {
    await Future.wait(subscriptions.map((subscription) => subscription.cancel()));
  }
}

Future<void> _settle(SourceSearchSession session) async {
  await session
      .watch()
      .firstWhere((states) => states.every((state) => !state.loading))
      .timeout(const Duration(seconds: 30));
}

void _require(bool condition, String outcome) {
  if (!condition) throw StateError(outcome);
}

Future<LibraryException> _reject(Future<void> Function() operation, String outcome) async {
  try {
    await operation();
  } on LibraryException catch (error) {
    return error;
  }
  throw StateError(outcome);
}

final class _SqlCounter extends QueryInterceptor {
  int selects = 0;
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    return executor.runSelect(statement, args);
  }
}

final class _CrashBeforeAssetPublication extends QueryInterceptor {
  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) async {
    if (statement.replaceAll('"', '').toLowerCase().startsWith('insert into library_assets')) {
      // Keep the isolate physically alive at the acknowledged SQL boundary;
      // only the parent SIGKILL may release this process, never clean teardown.
      final keepAlive = ReceivePort();
      stdout.writeln('LIBRARY_FILE_PUBLISHED_BEFORE_DB');
      await stdout.flush();
      await Completer<void>().future;
      keepAlive.close();
    }
    return await executor.runInsert(statement, args);
  }
}

Future<void> _crashChild(Directory directory) async {
  // flutter_tester may otherwise idle-exit while the asynchronous image codec
  // is preparing a frame. Harness liveness is separate from the SQL barrier.
  final frames = Timer.periodic(const Duration(milliseconds: 100), (_) {
    WidgetsBinding.instance.scheduleFrame();
  });
  final database = AppDatabase(
    NativeDatabase(File('${directory.path}/app.sqlite'))
        .interceptWith(_CrashBeforeAssetPublication()),
  );
  final library = await openLibrary(
    database: database,
    sources: const _UnavailableSources(),
    files: LibraryImageFiles(Directory('${directory.path}/assets')),
  );
  await library.assets.importCover(
    Platform.environment['LIBRARY_CRASH_ENTRY']!,
    File('assets/images/404_placeholder.png'),
  );
  frames.cancel();
  throw StateError('Crash barrier was not reached');
}

final class _UnavailableSources implements LibrarySources {
  const _UnavailableSources();
  @override
  Future<SourceResult<CatalogTitleDetails>> fetch(
    LibraryKey key, {
    PluginCancellationToken? cancellation,
  }) async => const SourceFailure(SourceMissing());
}

final class _SecureMemory extends FlutterSecureStorage {
  final Map<String, String> _values = {};
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _values[key];
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
  }
}
