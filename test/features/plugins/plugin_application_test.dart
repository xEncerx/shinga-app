import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutor, QueryInterceptor, TransactionExecutor;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';
import 'package:shinga/features/plugins/plugins.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previousHttpOverrides = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  tearDownAll(() => HttpOverrides.global = previousHttpOverrides);
  late _Fixture fixture;
  setUp(() async {
    fixture = await _Fixture.open();
  });
  tearDown(() async {
    await fixture.dispose();
    await fixture.directory.delete(recursive: true);
  });

  test('public template acquisition selects one bounded wrapper over real HTTPS', () async {
    final source = File('test/features/plugins/fixtures/provider.dart.txt').readAsStringSync();
    final bytes = PluginZipArchive.encode({
      'example-template-release-1/manifest.json': utf8.encode(_manifest()),
      'example-template-release-1/index.dart': utf8.encode(source),
      'example-template-release-1/ignored/manifest.json': utf8.encode('not selected'),
      'example-template-release-1/ignored.txt': utf8.encode('not materialized'),
    });
    final server = await _TemplateServer.start((request) async {
      request.response.add(bytes);
      await request.response.close();
    });
    addTearDown(server.close);
    await fixture.restart(transport: server);
    final project = await fixture.app.authoring.createFromTemplate(
      Uri.parse('https://github.com/example/example-template.git'),
      ref: 'release-1',
    );
    expect(server.requests.single.uri.path, '/example/example-template/zip/release-1');
    expect(server.requests.single.headers.value(HttpHeaders.hostHeader), 'codeload.github.com');
    expect(project.manifestText, _manifest());
    expect(project.sourceText, source);
    final directory = Directory('${fixture.directory.path}/projects/${project.id}');
    expect((await directory.list().toList()).map((file) => file.uri.pathSegments.last), [
      'draft.json',
    ]);
    final candidate = await fixture.app.authoring.prepareInstall(project);
    expect(candidate.signer, PluginSignerStatus.unsigned);
    candidate.discard();
    expect(fixture.app.manager.installed, isEmpty);
    await expectLater(
      fixture.app.authoring.createFromTemplate(Uri.parse('https://example.com/example/template')),
      throwsArgumentError,
    );
    expect(server.requests, hasLength(1));
  });

  test('template response and wrapper rejection never create a workspace', () async {
    var mode = 'redirect';
    final server = await _TemplateServer.start((request) async {
      if (mode == 'redirect') {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(HttpHeaders.locationHeader, '/not-followed');
      } else if (mode == 'oversize') {
        request.response.contentLength = PluginZipArchive.maxInputBytes + 1;
        request.response.add(List<int>.filled(PluginZipArchive.maxInputBytes + 1, 0));
      } else {
        request.response.add(
          PluginZipArchive.encode({
            'example-template-main/manifest.json': utf8.encode(_manifest()),
            'other-root/index.dart': utf8.encode('not selected'),
          }),
        );
      }
      await request.response.close();
    });
    addTearDown(server.close);
    await fixture.restart(transport: server);
    Future<PluginProject> acquire() => fixture.app.authoring.createFromTemplate(
      Uri.parse('https://github.com/example/example-template'),
      ref: 'main',
    );
    await expectLater(acquire(), throwsA(_preparationCode('project.snapshot_unavailable')));
    expect(server.requests, hasLength(1));
    mode = 'oversize';
    await expectLater(
      acquire(),
      throwsA(
        isA<PluginZipException>().having(
          (error) => error.failure,
          'bound',
          PluginZipFailure.tooLarge,
        ),
      ),
    );
    mode = 'wrapper';
    await expectLater(acquire(), throwsA(_preparationCode('project.wrapper_invalid')));
    expect(Directory('${fixture.directory.path}/projects').existsSync(), isFalse);
    expect(fixture.app.manager.installed, isEmpty);
  });

  test('template cancellation aborts an admitted stalled HTTPS response', () async {
    final streamed = Completer<void>();
    final release = Completer<void>();
    final server = await _TemplateServer.start((request) async {
      request.response.add([80, 75]);
      await request.response.flush();
      streamed.complete();
      await release.future;
      await request.response.close();
    });
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close();
    });
    await fixture.restart(transport: server);
    final cancellation = PluginCancellationController();
    final pending = fixture.app.authoring.createFromTemplate(
      Uri.parse('https://github.com/example/example-template'),
      cancellation: cancellation.token,
    );
    final observed = expectLater(pending, throwsA(_preparationCode('project.cancelled')));
    await streamed.future.timeout(const Duration(seconds: 5));
    cancellation.cancel();
    await observed.timeout(const Duration(seconds: 5));
    expect(Directory('${fixture.directory.path}/projects').existsSync(), isFalse);
  });

  test('shutdown cancels a stalled acquisition before returning', () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    final server = await _TemplateServer.start((request) async {
      entered.complete();
      await release.future;
      request.response.add([]);
      await request.response.close();
    });
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close();
    });
    await fixture.restart(transport: server);
    final pending = fixture.app.authoring.createFromTemplate(
      Uri.parse('https://github.com/example/example-template'),
    );
    final observed = expectLater(pending, throwsA(_preparationCode('project.cancelled')));
    await entered.future.timeout(const Duration(seconds: 5));
    await fixture.app.dispose().timeout(const Duration(seconds: 5));
    await observed;
    expect(Directory('${fixture.directory.path}/projects').existsSync(), isFalse);
  });

  for (final fromTemplate in [false, true]) {
    test(
      'shutdown drains paused ${fromTemplate ? 'template materialization' : 'project creation'}',
      () async {
        final source = File('test/features/plugins/fixtures/provider.dart.txt').readAsStringSync();
        final server = await _TemplateServer.start((request) async {
          request.response.add(
            PluginZipArchive.encode({
              'example-template-HEAD/manifest.json': utf8.encode(_manifest()),
              'example-template-HEAD/index.dart': utf8.encode(source),
            }),
          );
          await request.response.close();
        });
        addTearDown(server.close);
        await fixture.restart(transport: server);
        final pause = _DraftPause();
        addTearDown(pause.release);
        await IOOverrides.runWithIOOverrides(() async {
          final pending = fromTemplate
              ? fixture.app.authoring.createFromTemplate(
                  Uri.parse('https://github.com/example/example-template'),
                )
              : fixture.app.authoring.createProject(manifestText: _manifest(), sourceText: source);
          final observed = expectLater(pending, throwsA(_preparationCode('project.cancelled')));
          await pause.entered.future.timeout(const Duration(seconds: 5));
          var disposed = false;
          final disposal = fixture.app.dispose().then((_) => disposed = true);
          await Future<void>.value();
          expect(disposed, isFalse, reason: 'Admitted filesystem writes still own shutdown');
          expect(() => fixture.app.authoring.openProject('0' * 32), throwsStateError);
          expect(
            () => fixture.app.authoring.createProject(manifestText: '', sourceText: ''),
            throwsStateError,
          );
          expect(
            () => fixture.app.authoring.createFromTemplate(
              Uri.parse('https://github.com/example/example-template'),
            ),
            throwsStateError,
          );
          pause.release();
          await observed;
          await disposal;
          expect(disposed, isTrue);
          expect(await Directory('${fixture.directory.path}/projects').list().toList(), isEmpty);
        }, _DraftIo(pause));
      },
    );
  }

  test('shutdown drains paused reopen without publishing or rewriting the saved project', () async {
    final project = await fixture.project();
    final file = File('${fixture.directory.path}/projects/${project.id}/draft.json');
    final saved = await file.readAsString();
    await fixture.restart();
    final pause = _DraftPause();
    addTearDown(pause.release);
    await IOOverrides.runWithIOOverrides(() async {
      final reopening = fixture.app.authoring.openProject(project.id);
      final observed = expectLater(reopening, throwsA(_preparationCode('project.cancelled')));
      await pause.entered.future.timeout(const Duration(seconds: 5));
      var disposed = false;
      final disposal = fixture.app.dispose().then((_) => disposed = true);
      await Future<void>.value();
      expect(disposed, isFalse);
      pause.release();
      await observed;
      await disposal;
      expect(file.readAsStringSync(), saved);
      expect(() => fixture.app.authoring.openProject(project.id), throwsStateError);
    }, _DraftIo(pause, reading: true));
  });

  test('concurrent persisted project opens share one current editable owner', () async {
    final saved = await fixture.project();
    await fixture.restart();
    final io = _ProjectReadOrdering();
    addTearDown(io.release);
    await IOOverrides.runWithIOOverrides(() async {
      final first = fixture.app.authoring.openProject(saved.id);
      await io.first.entered.future.timeout(const Duration(seconds: 5));
      final second = fixture.app.authoring.openProject(saved.id);
      // If a second physical reader is ever admitted, capture its old bytes
      // before the first owner edits, then keep its publication behind the edit.
      if (io.readers > 1) await io.second.entered.future.timeout(const Duration(seconds: 5));
      io.first.release();
      final project = await first;
      final editor = fixture.app.authoring.openEditor(project);
      final changed = '${project.sourceText}\n// synthetic revision\n';
      await editor.update(sourceText: changed);
      io.second.release();
      final reopened = await second;
      expect(io.readers, 1);
      expect(identical(first, second), isTrue);
      expect(reopened, same(project));
      expect(reopened.sourceText, changed);
      expect(reopened.revision, 1);
      expect(await fixture.app.authoring.openProject(saved.id), same(project));
      expect(() => fixture.app.authoring.openEditor(reopened), throwsStateError);
      await editor.close();
      final nextEditor = fixture.app.authoring.openEditor(reopened);
      expect(nextEditor.project, same(project));
      expect(nextEditor.snapshot.revision, 1);
      final candidate = await fixture.app.authoring.prepareInstall(reopened);
      candidate.discard();
      expect(await fixture.app.authoring.exportZip(reopened), isNotEmpty);
    }, io);
  });

  test('failed persisted project open does not poison an explicit retry', () async {
    final project = await fixture.project();
    final file = File('${fixture.directory.path}/projects/${project.id}/draft.json');
    final original = await file.readAsString();
    await fixture.restart();
    await file.writeAsString('invalid JSON');
    await expectLater(fixture.app.authoring.openProject(project.id), throwsFormatException);
    await file.writeAsString(original);
    expect((await fixture.app.authoring.openProject(project.id)).sourceText, project.sourceText);
  });

  test(
    'author initialization is rejected by import and every authoring preparation boundary',
    () async {
      final base = File('test/features/plugins/fixtures/provider.dart.txt').readAsStringSync();
      final source = base.replaceFirst(
        'extends SourceProviderBase {',
        "extends SourceProviderBase { static final _probe = (() { print('AUTHOR_BOUNDARY'); return 1; })();",
      );
      final printed = <String>[];
      await runZoned(
        () async {
          final project = await fixture.app.authoring.createProject(
            manifestText: _manifest(),
            sourceText: source,
          );
          final editor = fixture.app.authoring.openEditor(project);
          expect((await editor.analyze()).valid, isFalse);
          await expectLater(
            fixture.app.authoring.prepareInstall(project),
            throwsA(isA<PluginPreparationException>()),
          );
          await expectLater(
            fixture.app.authoring.exportZip(project),
            throwsA(isA<PluginPreparationException>()),
          );
          final events = <PluginEditorEvent>[];
          final subscription = editor.events.listen(events.add);
          await editor.run(PluginRunSearch(CatalogSearchInput(query: 'query')));
          expect(events.whereType<PluginEditorRunSucceeded>(), isEmpty);
          await subscription.cancel();
          final manifest = utf8.encode(_manifest());
          final code = utf8.encode(source);
          final signature = await fixture.signing.sign(
            manifestBytes: manifest,
            entryPath: 'index.dart',
            entryBytes: code,
          );
          await expectLater(
            fixture.app.manager
                .openZip(
                  PluginZipArchive.encode({
                    'manifest.json': manifest,
                    'index.dart': code,
                    'signature.json': signature.toBytes(),
                  }),
                )
                .prepare(),
            throwsA(isA<PluginPreparationException>()),
          );
          expect(fixture.app.manager.installed, isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, text) => printed.add(text),
        ),
      );
      expect(printed.where((text) => text.contains('AUTHOR_BOUNDARY')), isEmpty);
    },
  );

  for (final failLength in [false, true]) {
    test(
      'precommit snapshot ${failLength ? 'length' : 'read'} failure restores installed execution',
      () async {
        final installed = await fixture.signedInstall(await fixture.project());
        final source = installed.reference;
        final record = fixture.persistence.registry.entries.single;
        final registry = File('${fixture.directory.path}/registry.json');
        final durable = await registry.readAsString();
        const failure = FileSystemException('snapshot unavailable');
        await IOOverrides.runWithIOOverrides(
          () async {
            await expectLater(
              fixture.app.manager.setEnabled(source, enabled: false),
              throwsA(same(failure)),
            );
          },
          _SnapshotIo(
            '${fixture.directory.path}/snapshots/${record.snapshotId}.json',
            failure,
            failLength,
          ),
        );
        expect(fixture.persistence.registry.entries.single, same(record));
        expect(fixture.app.manager.installed.single.enabled, isTrue);
        expect(fixture.app.manager.installed.single.readiness, PluginReadiness.ready);
        expect(await registry.readAsString(), durable);
        expect(
          await fixture.app.catalog.getTitle(SourceTitleReference(source, 'state')),
          isA<SourceSuccess<CatalogTitleDetails>>(),
        );
        await fixture.restart();
        expect(fixture.app.manager.installed.single.reference, source);
        expect(
          await fixture.app.catalog.getTitle(SourceTitleReference(source, 'state')),
          isA<SourceSuccess<CatalogTitleDetails>>(),
        );
      },
    );
  }

  test('failed editor physical close still drains application owners and accepted writes before DI teardown', () async {
    final barrier = await _InvocationBarrier.start();
    addTearDown(barrier.close);
    await fixture.restart(barrier: barrier);
    final project = await fixture.project();
    final source = (await fixture.signedInstall(
      project,
      grants: [NetworkHostPattern.tryParse('barrier.example.com')!],
    )).reference;
    final editor = fixture.app.authoring.openEditor(project);
    final failure = StateError('editor physical close failed');
    final boundary = _EditorCloseBoundary(failure);
    fixture
      ..shutdownFailure = failure
      ..failedDatabase = boundary;
    await runZoned(editor.readTestSettings, zoneValues: {#pluginHostStorageTransaction: boundary});
    final other = await fixture.project(id: 'dev.example.workspace');
    final writingEditor = fixture.app.authoring.openEditor(other);
    final pause = _DraftPause();
    final active = List.generate(8, (_) => fixture.app.catalog.openGlobalSearch('held'));
    final sessions = [...active];
    final subscriptions = <StreamSubscription<List<SourceSearchState>>>[];
    Future<void>? pendingWrite;
    Future<void>? observedDisposal;
    try {
      await barrier.waitForEight(source, active);
      final queued = fixture.app.catalog.openGlobalSearch('query');
      sessions.add(queued);
      expect(sessions.every((session) => session.states.single.loading), isTrue);
      // Join admitted operations without cancelling them or admitting another page.
      final work = sessions.map((session) => session.loadMore(source)).toList(growable: false);
      final delivered = <SourceSearchState>[];
      final ended = <Future<void>>[];
      for (final session in sessions) {
        final done = Completer<void>();
        ended.add(done.future);
        subscriptions.add(session.watch().listen(delivered.addAll, onDone: done.complete));
      }
      final dependencies = $MutableDependencies();
      var outerClosed = false;
      dependencies
        ..addDisposer(() async {
          outerClosed = true;
          expect(fixture.network.outstandingRequests, 0);
          await fixture.network.dispose();
        })
        ..addDisposer(fixture.app.dispose);
      await IOOverrides.runWithIOOverrides(() async {
        pendingWrite = writingEditor.update(sourceText: '${other.sourceText}\n');
        await pause.entered.future.timeout(const Duration(seconds: 5));
        final disposal = dependencies.dispose();
        final observed = expectLater(disposal, throwsA(same(failure)));
        observedDisposal = observed;
        await boundary.failed.future.timeout(const Duration(seconds: 5));
        expect(() => fixture.app.authoring.openProject(project.id), throwsStateError);
        expect(() => editor.update(sourceText: ''), throwsStateError);
        await Future.wait([...work, ...ended]).timeout(const Duration(seconds: 5));
        expect(sessions.every((session) => !session.states.single.loading), isTrue);
        expect(sessions.every((session) => session.states.single.items.isEmpty), isTrue);
        expect(delivered.every((state) => state.items.isEmpty), isTrue);
        expect(fixture.network.outstandingRequests, 0);
        expect(barrier.held, 8, reason: 'No response was released to finish the held calls');
        expect(outerClosed, isFalse, reason: 'Accepted workspace writes still own shutdown');
        pause.release();
        await pendingWrite;
        await observed.timeout(const Duration(seconds: 5));
        expect(outerClosed, isTrue);
        expect(identical(dependencies.dispose(), disposal), isTrue);
        await expectLater(editor.close(), throwsA(same(failure)));
        expect(boundary.closeAttempts, 1);
        expect(boundary.retained, isNotNull);
        expect(delivered.every((state) => state.items.isEmpty), isTrue);
      }, _DraftIo(pause));
    } finally {
      pause.release();
      await pendingWrite?.timeout(const Duration(seconds: 5));
      await Future.wait(sessions.map((session) => session.close()))
          .timeout(const Duration(seconds: 5));
      await Future.wait(subscriptions.map((subscription) => subscription.cancel()));
      await observedDisposal?.timeout(const Duration(seconds: 5));
    }
  });

  test('paused output consumers cannot block session or application shutdown', () async {
    final project = await fixture.project();
    await fixture.signedInstall(project);
    final editor = fixture.app.authoring.openEditor(project);
    final editorOutput = editor.events.listen((_) {})..pause();
    final session = fixture.app.catalog.openGlobalSearch('query');
    final searchOutput = session.watch().listen((_) {})..pause();
    final installedOutput = fixture.app.manager.watchInstalled().listen((_) {})..pause();
    await session.close().timeout(const Duration(seconds: 5));
    await editor.close().timeout(const Duration(seconds: 5));
    await fixture.app.dispose().timeout(const Duration(seconds: 5));
    await searchOutput.cancel();
    await editorOutput.cancel();
    await installedOutput.cancel();
  });

  test('unsigned imports cannot counterfeit genuine project provenance', () async {
    final project = await fixture.project();
    final bytes = PluginZipArchive.encode({
      'manifest.json': utf8.encode(project.manifestText),
      'index.dart': utf8.encode(project.sourceText),
    });
    await expectLater(
      fixture.app.manager.openZip(bytes).prepare(),
      throwsA(isA<PluginPreparationException>()),
    );
    final candidate = await fixture.app.authoring.prepareInstall(project);
    final installed = await fixture.install(candidate);
    expect(installed.origin, PluginOrigin.localProject);
    expect(installed.signer, PluginSignerStatus.unsigned);
    final editor = fixture.app.authoring.openEditor(project);
    await editor.update(manifestText: _manifest(version: '2.0.0'));
    final updated = await fixture.install(await fixture.app.authoring.prepareInstall(project));
    expect(updated.reference, installed.reference);
    await editor.close();
  });

  test('optional method absence and required configuration are explicit outcomes', () async {
    final project = await fixture.app.authoring.createProject(
      manifestText: _manifest(),
      sourceText: File('test/features/plugins/fixtures/optional_provider.dart.txt')
          .readAsStringSync(),
    );
    final installed = await fixture.signedInstall(project);
    expect(
      await fixture.app.catalog.getHome(installed.reference),
      isA<SourceUnsupported<CatalogHome>>(),
    );
    expect(
      await fixture.app.catalog.getInitialReadUrl(
        SourceTitleReference(installed.reference, 'title'),
      ),
      isA<SourceUnsupported<Uri>>(),
    );
    final editor = fixture.app.authoring.openEditor(project);
    final manifest = jsonDecode(_manifest(version: '2.0.0')) as Map<String, dynamic>;
    ((manifest['settings'] as List)[2] as Map<String, dynamic>)['required'] = true;
    await editor.update(manifestText: jsonEncode(manifest));
    final required = await fixture.signedInstall(project);
    expect(required.readiness, PluginReadiness.configurationRequired);
    expect(
      await fixture.app.catalog.getHome(required.reference),
      isA<SourceFailure<CatalogHome>>().having(
        (failure) => failure.code,
        'configuration boundary',
        'configuration-required',
      ),
    );
    final settings = await fixture.app.manager.readSettings(required.reference);
    await fixture.app.manager.patchSettings(
      required.reference,
      expectedRevision: settings.revision,
      changes: const [ReplacePluginSecret('token', 'configured')],
    );
    expect(
      await fixture.app.catalog.getHome(required.reference),
      isA<SourceUnsupported<CatalogHome>>(),
    );
    await editor.close();
  });

  test('idle search cursors cannot cross an artifact replacement', () async {
    final project = await fixture.project();
    final installed = await fixture.signedInstall(project);
    final session = fixture.app.catalog.openGlobalSearch('query');
    await _settle(session);
    final editor = fixture.app.authoring.openEditor(project);
    await editor.update(manifestText: _manifest(version: '2.0.0'));
    await fixture.signedInstall(project);
    await expectLater(session.loadMore(installed.reference), throwsStateError);
    expect(session.states.single.items, hasLength(1));
    expect(session.states.single.hasMore, isFalse);
    expect(
      _details(
        await fixture.app.catalog.getTitle(SourceTitleReference(installed.reference, 'state')),
      ),
      'state:1',
    );
    await session.close();
    await editor.close();
  });

  test('permission delta uses wildcard coverage and never approves an expanded apex', () async {
    String declaration(List<String> hosts) {
      final value = jsonDecode(_manifest()) as Map<String, dynamic>;
      value['permissions'] = {
        'network': {'hosts': hosts},
      };
      return jsonEncode(value);
    }

    final project = await fixture.app.authoring.createProject(
      manifestText: declaration(['*.example.com']),
      sourceText: File('test/features/plugins/fixtures/provider.dart.txt').readAsStringSync(),
    );
    final first = await fixture.app.manager
        .openZip(await fixture.app.authoring.exportZip(project))
        .prepare();
    final installed = await fixture.app.manager.install(
      first,
      grantedHosts: [NetworkHostPattern.tryParse('*.example.com')!],
      acknowledgedWarnings: first.warnings.toSet(),
    );
    final editor = fixture.app.authoring.openEditor(project);
    await editor.update(manifestText: declaration(['sub.example.com', '*.nested.example.com']));
    final narrowed = await fixture.app.manager
        .openZip(await fixture.app.authoring.exportZip(project))
        .prepare();
    expect(narrowed.expandedHosts, isEmpty);
    narrowed.discard();
    await editor.update(manifestText: declaration(['example.com', '*.nested.example.com']));
    final expanded = await fixture.app.manager
        .openZip(await fixture.app.authoring.exportZip(project))
        .prepare();
    expect(expanded.expandedHosts.map((host) => host.toString()), ['example.com']);
    expect(expanded.warnings, contains(PluginInstallWarning.expandedNetworkPermission));
    await expectLater(
      fixture.app.manager.install(
        expanded,
        grantedHosts: [NetworkHostPattern.tryParse('example.com')!],
        acknowledgedWarnings: {},
      ),
      throwsStateError,
    );
    expect(fixture.app.manager.installed.single.reference, installed.reference);
    expanded.discard();
    await editor.close();
  });

  test('signed decisions pin bytes, reject stale state, and duplicate is non-mutating', () async {
    final project = await fixture.project();
    final bytes = await fixture.app.authoring.exportZip(project);
    final operation = fixture.app.manager.openZip(bytes);
    final candidate = await operation.prepare();
    bytes.fillRange(0, bytes.length, 0);
    final initial = await fixture.install(candidate);
    final stale = await fixture.app.manager
        .openZip(await fixture.app.authoring.exportZip(project))
        .prepare();
    final editor = fixture.app.authoring.openEditor(project);
    await editor.update(manifestText: _manifest(version: '2.0.0'));
    final update = await fixture.app.manager
        .openZip(await fixture.app.authoring.exportZip(project))
        .prepare();
    await fixture.install(update);
    await expectLater(fixture.install(stale), throwsStateError);
    final duplicate = await fixture.app.manager
        .openZip(await fixture.app.authoring.exportZip(project))
        .prepare();
    expect(duplicate.kind, PluginInstallKind.duplicate);
    final current = await fixture.install(duplicate);
    expect(current.reference, initial.reference);
    operation.close();
    await expectLater(operation.prepare(), throwsStateError);
    await editor.close();
  });

  test(
    'authenticated downgrade preserves state; signer replacement and reinstall are clean',
    () async {
      final project = await fixture.project(version: '2.0.0');
      final first = await fixture.signedInstall(project);
      var view = await fixture.app.manager.readSettings(first.reference);
      view = await fixture.app.manager.patchSettings(
        first.reference,
        expectedRevision: view.revision,
        changes: const [
          SetPluginSetting('label', 'saved'),
          ReplacePluginSecret('token', 'private-token'),
        ],
      );
      final search = fixture.app.catalog.openGlobalSearch('query');
      await _settle(search);
      await search.close();
      final editor = fixture.app.authoring.openEditor(project);
      await editor.update(manifestText: _manifest());
      final candidate = await fixture.app.manager
          .openZip(await fixture.app.authoring.exportZip(project))
          .prepare();
      expect(candidate.kind, PluginInstallKind.downgrade);
      await expectLater(
        fixture.app.manager.install(candidate, grantedHosts: [], acknowledgedWarnings: {}),
        throwsStateError,
      );
      final lower = await fixture.install(candidate);
      expect(lower.reference, first.reference);
      expect((await fixture.app.manager.readSettings(lower.reference)).values['label'], 'saved');
      expect((await fixture.app.manager.readSettings(lower.reference)).secretsPresent, {'token'});
      expect(
        _details(
          await fixture.app.catalog.getTitle(SourceTitleReference(lower.reference, 'state')),
        ),
        'state:1',
      );
      final transfer = await fixture.app.signingIdentity.exportPrivateTransfer();
      final replacementIdentity = PluginSigningIdentity(secureStorage: _SecureMemory());
      await fixture.app.signingIdentity.importPrivateTransfer(
        await replacementIdentity.exportPrivateTransfer(),
        confirmed: true,
      );
      await replacementIdentity.dispose();
      final replacement = await fixture.app.manager
          .openZip(await fixture.app.authoring.exportZip(project))
          .prepare();
      expect(replacement.kind, PluginInstallKind.cleanReplacement);
      await expectLater(
        fixture.app.manager.install(
          replacement,
          grantedHosts: [],
          acknowledgedWarnings: replacement.warnings.toSet(),
        ),
        throwsStateError,
      );
      final clean = await fixture.install(replacement);
      expect(clean.reference, isNot(first.reference));
      expect((await fixture.app.manager.readSettings(clean.reference)).secretsPresent, isEmpty);
      expect(
        _details(
          await fixture.app.catalog.getTitle(SourceTitleReference(clean.reference, 'state')),
        ),
        'state:null',
      );
      await expectLater(fixture.app.manager.uninstall(first.reference), throwsStateError);
      await fixture.app.signingIdentity.importPrivateTransfer(transfer, confirmed: true);
      await editor.close();
      await fixture.restart();
      final restored = fixture.app.manager.installed.single;
      expect(restored.reference, clean.reference);
      expect(
        _details(
          await fixture.app.catalog.getTitle(SourceTitleReference(restored.reference, 'state')),
        ),
        'state:null',
      );
      await fixture.app.manager.uninstall(restored.reference);
      expect(fixture.app.manager.installed, isEmpty);
      final reopenedProject = await fixture.app.authoring.openProject(project.id);
      final reinstalled = await fixture.signedInstall(reopenedProject);
      expect(reinstalled.reference, isNot(restored.reference));
      expect(
        (await fixture.app.manager.readSettings(reinstalled.reference)).values['label'],
        'default',
      );
    },
  );

  test('typed catalog home and pagination preserve source identity and partial results', () async {
    final first = await fixture.signedInstall(await fixture.project());
    final second = await fixture.signedInstall(await fixture.project(id: 'dev.example.second'));
    final home = await fixture.app.catalog.getHome(first.reference) as SourceSuccess<CatalogHome>;
    expect(home.value.sections.map((section) => section.id), ['private', 'latest']);
    final view = await fixture.app.manager.readSettings(second.reference);
    await fixture.app.manager.patchSettings(
      second.reference,
      expectedRevision: view.revision,
      changes: const [SetPluginSetting('failHome', true)],
    );
    final updates = await fixture.app.catalog.watchGlobalHome().toList();
    expect(updates.first.every((source) => source.loading), isTrue);
    expect(
      updates.last.where((source) => source.result is SourceFailure<CatalogHome>),
      hasLength(1),
    );
    final success =
        updates.last.firstWhere((source) => source.source == first.reference).result!
            as SourceSuccess<CatalogHome>;
    expect(success.value.sections.map((section) => section.id), ['latest']);
    final session = fixture.app.catalog.openGlobalSearch('query');
    await _settle(session);
    expect(session.states, hasLength(2));
    expect(session.states.map((state) => state.items.single.reference).toSet(), hasLength(2));
    final searchSettings = await fixture.app.manager.readSettings(second.reference);
    await fixture.app.manager.patchSettings(
      second.reference,
      expectedRevision: searchSettings.revision,
      changes: const [SetPluginSetting('failSearch', true)],
    );
    await session.loadMore(second.reference);
    expect(
      session.states.firstWhere((state) => state.source == second.reference).failure,
      isNotNull,
    );
    final one = session.loadMore(first.reference);
    final two = session.loadMore(first.reference);
    expect(identical(one, two), isTrue);
    await one;
    expect(
      session.states.firstWhere((state) => state.source == first.reference).items,
      hasLength(2),
    );
    expect(session.states.firstWhere((state) => state.source == first.reference).hasMore, isFalse);
    expect(
      session.states.firstWhere((state) => state.source == second.reference).items,
      hasLength(1),
    );
    await session.close();
    await expectLater(session.loadMore(first.reference), throwsStateError);
  });

  test(
    'all six local selections validate against actual schema with no default injection',
    () async {
      final source = (await fixture.signedInstall(await fixture.project())).reference;
      final valid = CatalogSearchInput(
        query: 'query',
        values: {
          'text': const CatalogTextValue(''),
          'number': const CatalogNumberValue(0),
          'boolean': const CatalogBooleanValue(false),
          'single': const CatalogSingleChoiceValue('allowed-en'),
          'multi': CatalogMultiChoiceValue(
            positiveMode: CatalogPositiveMode.any,
            included: ['a'],
            excluded: ['b'],
          ),
          'range': const CatalogRangeValue(min: 0, max: 5),
        },
        sort: const CatalogSortSelection('order', CatalogSortDirection.ascending),
      );
      Future<void> matches(CatalogSearchInput input, List<String> expected) async {
        final session = fixture.app.catalog.openLocalSearch(source, input);
        try {
          await _settle(session);
          expect(session.states.single.failure, isNull);
          expect(session.states.single.items.map((item) => item.reference.titleId), expected);
        } finally {
          await session.close();
        }
      }

      await matches(CatalogSearchInput(query: 'catalog', values: valid.values, sort: valid.sort), [
        'b',
      ]);
      await matches(CatalogSearchInput(query: 'catalog'), ['b', 'a', 'c', 'd', 'e', 'f']);
      await matches(
        CatalogSearchInput(query: 'catalog', values: {'text': const CatalogTextValue('')}),
        ['b', 'a', 'd', 'e'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          values: {'text': const CatalogTextValue('not-active')},
        ),
        ['f'],
      );
      await matches(
        CatalogSearchInput(query: 'catalog', values: {'number': const CatalogNumberValue(0)}),
        ['b', 'a', 'e', 'f'],
      );
      await matches(
        CatalogSearchInput(query: 'catalog', values: {'boolean': const CatalogBooleanValue(false)}),
        ['b', 'a', 'd', 'f'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          values: {'single': const CatalogSingleChoiceValue('other')},
        ),
        ['c', 'd'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          values: {'range': const CatalogRangeValue(min: 0, max: 5)},
        ),
        ['b', 'a', 'd'],
      );
      await matches(
        CatalogSearchInput(query: 'catalog', values: {'range': const CatalogRangeValue(min: 8)}),
        ['c', 'f'],
      );
      await matches(
        CatalogSearchInput(query: 'catalog', values: {'range': const CatalogRangeValue(max: 0)}),
        ['a'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          values: {
            'multi': CatalogMultiChoiceValue(
              positiveMode: CatalogPositiveMode.any,
              included: ['a', 'b'],
            ),
          },
        ),
        ['b', 'a', 'c', 'd', 'f'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          values: {
            'multi': CatalogMultiChoiceValue(
              positiveMode: CatalogPositiveMode.all,
              included: ['a', 'b'],
            ),
          },
        ),
        ['a'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          values: {
            'multi': CatalogMultiChoiceValue(
              positiveMode: CatalogPositiveMode.any,
              excluded: ['b'],
            ),
          },
        ),
        ['b', 'e', 'f'],
      );
      await matches(
        CatalogSearchInput(
          query: 'catalog',
          sort: const CatalogSortSelection('order', CatalogSortDirection.ascending),
        ),
        ['f', 'a', 'b', 'c', 'd', 'e'],
      );
      final beforeInvalid = _details(
        await fixture.app.catalog.getTitle(SourceTitleReference(source, 'state')),
      );
      final invalid = <CatalogSearchInput>[
        CatalogSearchInput(values: {'unknown': const CatalogTextValue('x')}),
        CatalogSearchInput(values: {'text': const CatalogBooleanValue(false)}),
        CatalogSearchInput(values: {'number': const CatalogNumberValue(11)}),
        CatalogSearchInput(values: {'single': const CatalogSingleChoiceValue('absent')}),
        CatalogSearchInput(
          values: {
            'multi': CatalogMultiChoiceValue(
              positiveMode: CatalogPositiveMode.all,
              included: ['absent'],
            ),
          },
        ),
        CatalogSearchInput(values: {'range': const CatalogRangeValue(max: 11)}),
        CatalogSearchInput(
          sort: const CatalogSortSelection('order', CatalogSortDirection.descending),
        ),
      ];
      for (final input in invalid) {
        final rejected = fixture.app.catalog.openLocalSearch(source, input);
        await _settle(rejected);
        expect(rejected.states.single.failure?.code, startsWith('search.selection.'));
        expect(rejected.states.single.items, isEmpty);
        await rejected.close();
      }
      expect(
        _details(await fixture.app.catalog.getTitle(SourceTitleReference(source, 'state'))),
        beforeInvalid,
      );
      final concurrent = List.generate(
        8,
        (_) => fixture.app.catalog.openLocalSearch(source, valid),
      );
      await Future.wait(concurrent.map(_settle)).timeout(const Duration(seconds: 60));
      expect(concurrent.every((session) => session.states.single.failure == null), isTrue);
      await Future.wait(concurrent.map((session) => session.close()));
    },
  );

  test('queued local search validates actual new settings and locale without dropping admitted results', () async {
    final barrier = await _InvocationBarrier.start();
    addTearDown(barrier.close);
    await fixture.restart(barrier: barrier);
    final source = (await fixture.signedInstall(
      await fixture.project(),
      grants: [NetworkHostPattern.tryParse('barrier.example.com')!],
    )).reference;
    final admitted = List.generate(8, (_) => fixture.app.catalog.openGlobalSearch('held'));
    final sessions = [...admitted];
    try {
      await barrier.waitForEight(source, admitted);
      expect(admitted.every((session) => session.states.single.loading), isTrue);
      final queued = fixture.app.catalog.openLocalSearch(
        source,
        CatalogSearchInput(
          query: 'query',
          values: {'single': const CatalogSingleChoiceValue('changed-fr')},
        ),
      );
      sessions.add(queued);
      expect(queued.states.single.loading, isTrue);
      expect(barrier.held, 8);
      final view = await fixture.app.manager.readSettings(source);
      final patched = await fixture.app.manager.patchSettings(
        source,
        expectedRevision: view.revision,
        changes: const [SetPluginSetting('label', 'new'), SetPluginSetting('option', 'changed')],
      );
      fixture.locale = LocaleTag.tryParse('fr')!;
      await barrier.release();
      await Future.wait([...admitted.map(_settle), _settle(queued)]);
      expect(admitted.every((session) => session.states.single.failure == null), isTrue);
      expect(
        admitted.every(
          (session) =>
              session.states.single.environment!.settingsRevision < patched.revision &&
              session.states.single.environment!.locale.value == 'en',
        ),
        isTrue,
      );
      expect(queued.states.single.failure, isNull);
      expect(queued.states.single.environment!.settingsRevision, patched.revision);
      expect(queued.states.single.environment!.locale.value, 'fr');
    } finally {
      await Future.wait(sessions.map((session) => session.close()))
          .timeout(const Duration(seconds: 5));
    }
  });

  test('disable cancels active and queued calls before database retirement', () async {
    final barrier = await _InvocationBarrier.start();
    addTearDown(barrier.close);
    await fixture.restart(barrier: barrier);
    final source = (await fixture.signedInstall(
      await fixture.project(),
      grants: [NetworkHostPattern.tryParse('barrier.example.com')!],
    )).reference;
    final active = List.generate(8, (_) => fixture.app.catalog.openGlobalSearch('held'));
    final sessions = [...active];
    try {
      await barrier.waitForEight(source, active);
      expect(active.every((session) => session.states.single.loading), isTrue);
      final queued = fixture.app.catalog.openGlobalSearch('query');
      sessions.add(queued);
      expect(queued.states.single.loading, isTrue);
      expect(barrier.held, 8);
      await fixture.app.manager.setEnabled(source, enabled: false);
      await Future.wait([...active.map(_settle), _settle(queued)]);
      expect(
        sessions.every(
          (session) => session.states.single.items.isEmpty && session.states.single.failure != null,
        ),
        isTrue,
      );
      await fixture.app.manager.uninstall(source);
      expect(fixture.app.manager.installed, isEmpty);
    } finally {
      await Future.wait(sessions.map((session) => session.close()))
          .timeout(const Duration(seconds: 5));
    }
  });

  test(
    'editor snapshots, isolated settings/logs/storage and cancellation use production execution',
    () async {
      final project = await fixture.project();
      final installed = await fixture.signedInstall(project);
      final editor = fixture.app.authoring.openEditor(project);
      final events = <PluginEditorEvent>[];
      final subscription = editor.events.listen(events.add);
      final report = await editor.analyze();
      expect(report.valid, isTrue);
      expect(report.methods, hasLength(5));
      final view = await editor.readTestSettings();
      await editor.patchTestSettings(
        expectedRevision: view.revision,
        changes: const [
          SetPluginSetting('label', 'draft'),
          ReplacePluginSecret('token', 'private-token'),
        ],
      );
      await editor.run(PluginRunSearch(CatalogSearchInput(query: 'query')));
      expect(
        events.whereType<PluginEditorRunSucceeded>().last.value,
        isA<PluginRunSearchValue>().having(
          (value) => value.items.single.title.values.values.single,
          'isolated setting',
          startsWith('draft:1:'),
        ),
      );
      expect(
        events.whereType<PluginEditorLog>().map((event) => event.entry.message).join(),
        isNot(contains('private-token')),
      );
      expect(
        _details(
          await fixture.app.catalog.getTitle(SourceTitleReference(installed.reference, 'state')),
        ),
        'state:null',
      );
      final revision = editor.snapshot.revision;
      final started = editor.events
          .where((event) => event is PluginEditorLog && event.entry.message == 'started')
          .first;
      final running = editor.run(PluginRunSearch(CatalogSearchInput(query: 'slow')));
      await started.timeout(const Duration(seconds: 60));
      await editor.update(sourceText: '${project.sourceText}\n');
      await editor.cancel();
      await running;
      expect(events.whereType<PluginEditorRunCancelled>().last.revision, revision);
      await editor.clearTestState();
      await editor.run(const PluginRunTitle('state'));
      expect(
        (events.whereType<PluginEditorRunSucceeded>().last.value as PluginRunTitleValue)
            .title
            .preview
            .title
            .values
            .values
            .single,
        'state:null',
      );
      await editor.update(sourceText: 'invalid dart source {');
      final invalid = await editor.analyze();
      expect(invalid.valid, isFalse);
      expect(
        invalid.diagnostics.whereType<PackageDiagnostic>().any(
          (diagnostic) => diagnostic.sourceSpan != null,
        ),
        isTrue,
      );
      expect(editor.currentAnalysis?.snapshot.revision, editor.snapshot.revision);
      await editor.close();
      await subscription.cancel();
    },
  );

  test('deterministic signed export and explicit identity transfer survive restart', () async {
    final project = await fixture.project();
    final before = await fixture.app.signingIdentity.readPublicInfo();
    final transfer = await fixture.app.signingIdentity.exportPrivateTransfer();
    final first = await fixture.app.authoring.exportZip(project);
    expect(await fixture.app.authoring.exportZip(project), first);
    expect(
      utf8.decode(first, allowMalformed: true),
      isNot(contains((jsonDecode(transfer) as Map)['seed'])),
    );
    await fixture.restart();
    expect((await fixture.app.signingIdentity.readPublicInfo()).publicKey, before.publicKey);
    await fixture.app.signingIdentity.importPrivateTransfer(transfer, confirmed: true);
    final candidate = await fixture.app.manager.openZip(first).prepare();
    expect(candidate.signer, PluginSignerStatus.unknownSigned);
    expect((await fixture.install(candidate)).signerKey, before.publicKey);
  });
}

Future<void> _settle(SourceSearchSession session) async {
  await session
      .watch()
      .firstWhere((states) => states.every((state) => !state.loading))
      .timeout(const Duration(seconds: 10));
}

String _details(SourceResult<CatalogTitleDetails> result) =>
    (result as SourceSuccess<CatalogTitleDetails>).value.preview.title.values.values.single;
String _manifest({String id = 'dev.example.source', String version = '1.0.0'}) => jsonEncode({
  'manifestVersion': 1,
  'id': id,
  'name': 'Example Source',
  'version': version,
  'pluginApiVersion': 1,
  'entry': 'index.dart',
  'permissions': {
    'network': {
      'hosts': ['example.com', 'barrier.example.com'],
    },
  },
  'settings': [
    {
      'id': 'label',
      'type': 'text',
      'label': {'en': 'Label'},
      'defaultValue': 'default',
    },
    {
      'id': 'option',
      'type': 'text',
      'label': {'en': 'Option'},
      'defaultValue': 'allowed',
    },
    {
      'id': 'token',
      'type': 'secret',
      'label': {'en': 'Token'},
    },
    {
      'id': 'failHome',
      'type': 'boolean',
      'label': {'en': 'Fail home'},
      'defaultValue': false,
    },
    {
      'id': 'failSearch',
      'type': 'boolean',
      'label': {'en': 'Fail search'},
      'defaultValue': false,
    },
  ],
});

final class _Fixture {
  _Fixture(this.directory, this.secure);
  final Directory directory;
  final _SecureMemory secure;
  LocaleTag locale = LocaleTag.tryParse('en')!;
  late PluginHostPersistence persistence;
  late PluginNetworkService network;
  late PluginSigningIdentity signing;
  late PluginApplication app;
  Object? shutdownFailure;
  _EditorCloseBoundary? failedDatabase;
  static Future<_Fixture> open() async {
    final fixture = _Fixture(await Directory.systemTemp.createTemp('source-api-'), _SecureMemory());
    await fixture._open();
    return fixture;
  }

  Future<void> _open({_InvocationBarrier? barrier}) async {
    persistence = PluginHostPersistence(
      directory: directory,
      currentLocale: () => locale,
      secureStorage: secure,
    );
    network = barrier?.network() ?? PluginNetworkService();
    signing = PluginSigningIdentity(secureStorage: secure);
    app = await PluginApplication.open(
      persistence: persistence,
      network: network,
      signingIdentity: signing,
      currentLocale: () => locale,
      platform: 'windows',
    );
  }

  Future<PluginProject> project({String id = 'dev.example.source', String version = '1.0.0'}) =>
      app.authoring.createProject(
        manifestText: _manifest(id: id, version: version),
        sourceText: File('test/features/plugins/fixtures/provider.dart.txt').readAsStringSync(),
      );
  Future<InstalledPlugin> install(
    PluginInstallCandidate candidate, {
    List<NetworkHostPattern> grants = const [],
  }) => app.manager.install(
    candidate,
    grantedHosts: grants,
    acknowledgedWarnings: candidate.warnings.toSet(),
    cleanReplacement: candidate.kind == PluginInstallKind.cleanReplacement,
  );
  Future<InstalledPlugin> signedInstall(
    PluginProject project, {
    List<NetworkHostPattern> grants = const [],
  }) async => await install(
    await app.manager.openZip(await app.authoring.exportZip(project)).prepare(),
    grants: grants,
  );
  Future<void> restart({HttpOverrides? transport, _InvocationBarrier? barrier}) async {
    await dispose();
    if (transport == null) {
      await _open(barrier: barrier);
    } else {
      await HttpOverrides.runWithHttpOverrides(_open, transport);
    }
  }

  Future<void> dispose() async {
    try {
      for (final close in [app.dispose, signing.dispose, network.dispose, persistence.dispose]) {
        try {
          await close();
        } on Object catch (error) {
          if (!identical(error, shutdownFailure)) rethrow;
        }
      }
    } finally {
      await failedDatabase?.release();
    }
  }
}

final class _SecureMemory extends FlutterSecureStorage {
  final Map<String, String> values = {};
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];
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
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

Matcher _preparationCode(String code) =>
    isA<PluginPreparationException>().having((error) => error.code, 'failure', code);

// Real TLS and HttpClient response handling; only socket routing and test trust
// differ from production. No production URI, redirect, or reader path is replaced.
final class _TemplateServer extends HttpOverrides {
  _TemplateServer(this.server, this.certificate);
  final HttpServer server;
  final List<int> certificate;
  final List<HttpRequest> requests = [];

  static Future<_TemplateServer> start(Future<void> Function(HttpRequest) respond) async {
    final certificate = File('test/features/plugins/fixtures/template_cert.pem').readAsBytesSync();
    final key = File('test/features/plugins/fixtures/template_key.pem').readAsBytesSync();
    final context = SecurityContext()
      ..useCertificateChainBytes(certificate)
      ..usePrivateKeyBytes(key);
    final fixture = _TemplateServer(
      await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, context),
      certificate,
    );
    fixture.server.listen((request) async {
      fixture.requests.add(request);
      try {
        await respond(request);
      } on SocketException {
        // The consumer may abort a rejected or cancelled response.
      } on HttpException {
        // Oversized declared responses are intentionally not materialized.
      }
    });
    return fixture;
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final trust = SecurityContext(withTrustedRoots: true)..setTrustedCertificatesBytes(certificate);
    return super.createHttpClient(trust)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = ((uri, proxyHost, proxyPort) async {
        if (uri.host != 'codeload.github.com') {
          return uri.scheme == 'https'
              ? await SecureSocket.startConnect(uri.host, uri.port, context: trust)
              : await Socket.startConnect(uri.host, uri.port);
        }
        final tcp = await Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
        Socket? connected;
        final tls = tcp.socket.then((socket) {
          connected = socket;
          return SecureSocket.secure(socket, host: uri.host, context: trust);
        });
        return ConnectionTask.fromSocket(tls, () {
          tcp.cancel();
          connected?.destroy();
        });
      });
  }

  Future<void> close() async {
    await server.close(force: true);
  }
}

final class _DraftPause {
  final entered = Completer<void>();
  final _released = Completer<void>();
  Future<void> hold() {
    entered.complete();
    return _released.future;
  }

  void release() {
    if (!_released.isCompleted) _released.complete();
  }
}

// The filesystem stays real; the admitted write/read cannot finish until released.
final class _DraftIo extends IOOverrides {
  _DraftIo(this.pause, {this.reading = false});
  final _DraftPause pause;
  final bool reading;
  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith(reading ? '/draft.json' : '/draft.json.pending')
        ? _PausedDraft(file, pause)
        : file;
  }
}

final class _PausedDraft implements File {
  _PausedDraft(this.file, this.pause);
  final File file;
  final _DraftPause pause;
  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    await pause.hold();
    return await file.writeAsString(contents, mode: mode, encoding: encoding, flush: flush);
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async {
    final text = await file.readAsString(encoding: encoding);
    await pause.hold();
    return text;
  }

  @override
  Future<int> length() => file.length();
  @override
  Future<File> rename(String newPath) => file.rename(newPath);
  @override
  String get path => file.path;
  @override
  Uri get uri => file.uri;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Requests traverse the real SDK, host network policy and HTTP service. Only
// checked public-address socket routing targets this local HTTP response owner.
final class _InvocationBarrier {
  _InvocationBarrier(this.server) {
    server.listen((request) {
      final work = _respond(request);
      _work.add(work);
      unawaited(work.whenComplete(() => _work.remove(work)));
    });
  }
  final HttpServer server;
  final _eight = Completer<void>();
  final _released = Completer<void>();
  final Set<Future<void>> _work = {};
  Future<void>? _closure;
  int held = 0;

  static Future<_InvocationBarrier> start() async =>
      _InvocationBarrier(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  PluginNetworkService network() => PluginNetworkService(
    resolver: (_) async => [InternetAddress('93.184.216.34')],
    connector: (address, port) {
      if (address.address != '93.184.216.34' || port != 80) {
        throw StateError('Unexpected barrier transport');
      }
      return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
    },
  );

  Future<void> _respond(HttpRequest request) async {
    if (request.uri.path != '/hold') throw StateError('Unexpected barrier operation');
    held++;
    if (held == 8) _eight.complete();
    try {
      await _released.future;
      request.response.write('released');
      await request.response.close();
    } on SocketException {
      // Cancellation may physically abort the response before explicit release.
    } on HttpException {
      // The invocation may already have been cancelled by its owner.
    } finally {
      held--;
    }
  }

  Future<void> waitForEight(SourceReference source, List<SourceSearchSession> sessions) async {
    final premature = Completer<void>();
    final ready = Future.any([_eight.future, premature.future]);
    final subscriptions = sessions
        .map(
          (session) => session.watch().listen((states) {
            final state = states.firstWhere((state) => state.source == source);
            if (!_eight.isCompleted && !state.loading && !premature.isCompleted) {
              premature.completeError(
                StateError(
                  'Held invocation ended before HTTP admission: ${state.failure?.code ?? "success"}',
                ),
              );
            }
          }),
        )
        .toList(growable: false);
    try {
      await ready.timeout(const Duration(seconds: 10));
    } finally {
      await Future.wait(subscriptions.map((subscription) => subscription.cancel()));
    }
  }

  Future<void> release() async {
    if (!_released.isCompleted) _released.complete();
    await Future.wait(_work.toList()).timeout(const Duration(seconds: 5));
  }

  Future<void> close() => _closure ??= _close();
  Future<void> _close() async {
    try {
      await release();
    } finally {
      await server.close(force: true);
    }
  }
}

// Retain real Dart HTTP while replacing Flutter's default 400-response client.
final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}

final class _SnapshotIo extends IOOverrides {
  _SnapshotIo(this.target, this.failure, this.failLength);
  final String target;
  final FileSystemException failure;
  final bool failLength;
  bool failed = false;
  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path == target ? _SnapshotFile(file, this) : file;
  }

  void check(bool length) {
    if (!failed && failLength == length) {
      failed = true;
      throw failure;
    }
  }
}

final class _SnapshotFile implements File {
  _SnapshotFile(this.file, this.fault);
  final File file;
  final _SnapshotIo fault;
  @override
  Future<int> length() async {
    fault.check(true);
    return await file.length();
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async {
    fault.check(false);
    return await file.readAsString(encoding: encoding);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Intercepts the actual Drift close before underlying SQLite release.
final class _EditorCloseBoundary extends QueryInterceptor {
  _EditorCloseBoundary(this.failure);
  final StateError failure;
  final failed = Completer<void>();
  QueryExecutor? retained;
  int closeAttempts = 0;
  @override
  Future<void> close(QueryExecutor inner) async {
    if (inner is TransactionExecutor) return await inner.close();
    closeAttempts++;
    retained = inner;
    if (!failed.isCompleted) failed.complete();
    throw failure;
  }

  Future<void> release() async {
    await retained?.close();
    retained = null;
  }
}

final class _ProjectReadOrdering extends IOOverrides {
  final first = _DraftPause();
  final second = _DraftPause();
  int readers = 0;
  void release() {
    first.release();
    second.release();
  }

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('/draft.json') ? _OrderedProjectFile(file, this) : file;
  }
}

final class _OrderedProjectFile implements File {
  _OrderedProjectFile(this.file, this.ordering);
  final File file;
  final _ProjectReadOrdering ordering;
  int? slot;
  @override
  Future<int> length() {
    slot ??= ++ordering.readers;
    return file.length();
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async {
    final captured = await file.readAsString(encoding: encoding);
    await (slot == 1 ? ordering.first : ordering.second).hold();
    return captured;
  }

  @override
  String get path => file.path;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
