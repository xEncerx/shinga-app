import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Exercises real application APIs without a widget frontend or test assertions.
///
/// SQLite, archive authentication, Ed25519, scheduler, D4rt and host capabilities
/// are production implementations. Only OS secure storage uses an explicit
/// in-memory seam; this scenario does not claim operating-system vault proof.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final previousHttpOverrides = HttpOverrides.current;
  HttpOverrides.global = _FixtureHttpOverrides();
  final directory = await Directory.systemTemp.createTemp('plugin-application-');
  final secure = _SecureMemory();
  var locale = LocaleTag.tryParse('en')!;
  late PluginHostPersistence persistence;
  late PluginNetworkService network;
  late PluginSigningIdentity signing;
  late PluginApplication app;
  var barrier = await _InvocationBarrier.start();
  Future<void> open() async {
    persistence = PluginHostPersistence(
      directory: directory,
      currentLocale: () => locale,
      secureStorage: secure,
    );
    network = barrier.network();
    signing = PluginSigningIdentity(secureStorage: secure);
    app = await PluginApplication.open(
      persistence: persistence,
      network: network,
      signingIdentity: signing,
      currentLocale: () => locale,
      platform: 'windows',
    );
  }

  Future<void> close() async {
    await app.dispose();
    await signing.dispose();
    await network.dispose();
    await persistence.dispose();
  }

  Future<InstalledPlugin> approve(
    PluginInstallCandidate candidate, {
    List<NetworkHostPattern> grants = const [],
  }) => app.manager.install(
    candidate,
    grantedHosts: grants,
    acknowledgedWarnings: candidate.warnings.toSet(),
    cleanReplacement: candidate.kind == PluginInstallKind.cleanReplacement,
  );
  await open();
  try {
    final code = await File('test/features/plugins/fixtures/provider.dart.txt').readAsString();
    var project = await app.authoring.createProject(manifestText: _manifest(), sourceText: code);
    final exported = await app.authoring.exportZip(project);
    _require(
      _same(exported, await app.authoring.exportZip(project)),
      'deterministic signed export',
    );
    final selected = PluginZipArchive.open(exported);
    final archive = Archive();
    for (final name in selected.files) {
      archive.add(ArchiveFile.bytes(name, await selected.read(name, maxBytes: 256 * 1024)));
    }
    final encrypted = ZipEncoder(
      password: String.fromCharCodes(utf8.encode('пароль🔑')),
    ).encodeBytes(archive);
    final acquisition = app.manager.openZip(encrypted);
    _require(acquisition.state == PluginPackageOpenState.passwordRequired, 'password prompt');
    await _reject(
      acquisition.prepare,
      (error) => error is PluginZipException && error.failure == PluginZipFailure.passwordRequired,
    );
    await _reject(
      () => acquisition.prepare(password: 'wrong'),
      (error) => error is PluginZipException && error.failure == PluginZipFailure.decryptionFailed,
    );
    final candidate = await acquisition.prepare(password: 'пароль🔑');
    _require(
      candidate.signer == PluginSignerStatus.unknownSigned &&
          candidate.warnings.contains(PluginInstallWarning.unknownSigner),
      'authenticated unknown signer warning',
    );
    final cancelled = app.manager.openZip(encrypted)..close();
    await _reject(() => cancelled.prepare(password: 'пароль🔑'), (error) => error is StateError);
    _require(app.manager.installed.isEmpty, 'cancel leaves installation untouched');
    final first = await approve(
      candidate,
      grants: [NetworkHostPattern.tryParse('barrier.example.com')!],
    );
    _require(acquisition.state == PluginPackageOpenState.candidateReady, 'candidate state');
    final signedFiles = <String, List<int>>{};
    for (final name in selected.files) {
      signedFiles[name] = await selected.read(name, maxBytes: 256 * 1024);
    }
    signedFiles['index.dart'] = [...signedFiles['index.dart']!, 32];
    await _reject(
      () => app.manager.openZip(PluginZipArchive.encode(signedFiles)).prepare(),
      (error) => error is PluginPreparationException,
    );
    var settings = await app.manager.readSettings(first.reference);
    settings = await app.manager.patchSettings(
      first.reference,
      expectedRevision: settings.revision,
      changes: const [
        SetPluginSetting('label', 'configured'),
        ReplacePluginSecret('token', 'private-token'),
      ],
    );
    _require(
      settings.secretsPresent.contains('token') && !settings.values.containsKey('token'),
      'masked settings',
    );
    final schema = await app.catalog.getSearchSchema(first.reference);
    _require(schema is SourceSuccess<CatalogSearchSchema>, 'search schema');
    final local = app.catalog.openLocalSearch(
      first.reference,
      CatalogSearchInput(
        query: 'query',
        values: {'single': const CatalogSingleChoiceValue('allowed-en')},
      ),
    );
    await _settle(local);
    _require(
      local.states.single.failure == null && local.states.single.items.length == 1,
      'typed local search',
    );
    await local.loadMore(first.reference);
    _require(
      local.states.single.items.length == 2 && !local.states.single.hasMore,
      'private continuation resume',
    );
    await local.close();
    final home = await app.catalog.getHome(first.reference);
    _require(
      home is SourceSuccess<CatalogHome> && home.value.sections.length == 2,
      'ordered local home',
    );
    _require(
      await app.catalog.getTitle(SourceTitleReference(first.reference, 'state'))
          is SourceSuccess<CatalogTitleDetails>,
      'title details',
    );
    _require(
      await app.catalog.getInitialReadUrl(SourceTitleReference(first.reference, 'state'))
          is SourceSuccess<Uri>,
      'initial read URL',
    );
    _require(
      !app.manager
          .readLogs(first.reference)
          .entries
          .any((entry) => entry.message.contains('private-token')),
      'redacted production logs',
    );
    stdout.writeln('PASS acquisition/password/signature/configuration/all-five-methods/pagination');

    final admitted = List.generate(8, (_) => app.catalog.openGlobalSearch('held'));
    final admittedSessions = [...admitted];
    try {
      await barrier.waitForEight(first.reference, admitted);
      _require(
        admitted.every((session) => session.states.single.loading),
        'eight simultaneously held invocations',
      );
      final queuedLocal = app.catalog.openLocalSearch(
        first.reference,
        CatalogSearchInput(
          query: 'query',
          values: {'single': const CatalogSingleChoiceValue('changed-fr')},
        ),
      );
      admittedSessions.add(queuedLocal);
      _require(
        queuedLocal.states.single.loading && barrier.held == 8,
        'ninth local invocation queued behind held work',
      );
      final beforePatch = await app.manager.readSettings(first.reference);
      final afterPatch = await app.manager.patchSettings(
        first.reference,
        expectedRevision: beforePatch.revision,
        changes: const [SetPluginSetting('option', 'changed')],
      );
      locale = LocaleTag.tryParse('fr')!;
      await barrier.release();
      await Future.wait([...admitted.map(_settle), _settle(queuedLocal)]);
      _require(
        admitted.every(
          (session) =>
              session.states.single.failure == null &&
              session.states.single.environment!.locale.value == 'en',
        ),
        'admitted old environment remains deliverable',
      );
      _require(
        queuedLocal.states.single.failure == null &&
            queuedLocal.states.single.environment!.settingsRevision == afterPatch.revision &&
            queuedLocal.states.single.environment!.locale.value == 'fr',
        'queued actual coherent schema attribution',
      );
    } finally {
      await Future.wait(admittedSessions.map((session) => session.close()))
          .timeout(const Duration(seconds: 5));
    }
    stdout.writeln('PASS queued-settings/locale/schema-coherence/eight-worker-no-deadlock');

    final secondProject = await app.authoring.createProject(
      manifestText: _manifest(id: 'dev.example.sibling'),
      sourceText: code,
    );
    final sibling = await approve(
      await app.manager.openZip(await app.authoring.exportZip(secondProject)).prepare(),
    );
    final siblingSettings = await app.manager.readSettings(sibling.reference);
    await app.manager.patchSettings(
      sibling.reference,
      expectedRevision: siblingSettings.revision,
      changes: const [SetPluginSetting('failHome', true)],
    );
    final globalHome = await app.catalog.watchGlobalHome().toList();
    _require(
      globalHome.length >= 3 &&
          globalHome.last.any((source) => source.result is SourceFailure<CatalogHome>),
      'incremental partial home',
    );
    final successfulHome =
        globalHome.last.firstWhere((source) => source.source == first.reference).result!
            as SourceSuccess<CatalogHome>;
    _require(
      successfulHome.value.sections.every((section) => section.kind != CatalogHomeKind.custom),
      'global custom exclusion',
    );
    final global = app.catalog.openGlobalSearch('query');
    await _settle(global);
    _require(
      global.states.every((source) => source.failure == null && source.items.length == 1),
      'global query-only search',
    );
    _require(
      global.states.map((source) => source.items.single.reference).toSet().length == 2,
      'source-scoped identities',
    );
    final pageSettings = await app.manager.readSettings(sibling.reference);
    await app.manager.patchSettings(
      sibling.reference,
      expectedRevision: pageSettings.revision,
      changes: const [SetPluginSetting('failSearch', true)],
    );
    await global.loadMore(sibling.reference);
    _require(
      global.states.firstWhere((state) => state.source == sibling.reference).failure != null &&
          global.states.every((state) => state.items.length == 1),
      'search page failure retains sibling/prior items',
    );
    await global.close();
    final controller = app.catalog.createSearchController();
    final oldFlow = await controller.replaceGlobal('slow');
    await controller.replaceGlobal('query');
    await _reject(() => oldFlow.loadMore(first.reference), (error) => error is StateError);
    await controller.close();
    stdout.writeln('PASS incremental-partial-home/global-search/source-identity/query-replacement');

    var editor = app.authoring.openEditor(project);
    final editorEvents = <PluginEditorEvent>[];
    final subscription = editor.events.listen(editorEvents.add);
    _require((await editor.analyze()).valid, 'shared editor analysis');
    var testSettings = await editor.readTestSettings();
    testSettings = await editor.patchTestSettings(
      expectedRevision: testSettings.revision,
      changes: const [
        SetPluginSetting('label', 'draft'),
        ReplacePluginSecret('token', 'draft-secret'),
      ],
    );
    await editor.run(PluginRunSearch(CatalogSearchInput(query: 'query')));
    final run = editorEvents.whereType<PluginEditorRunSucceeded>().last;
    _require(
      (run.value as PluginRunSearchValue).items.single.title.values.values.single.startsWith(
        'draft:1:',
      ),
      'isolated test settings/storage',
    );
    _require(
      editorEvents.whereType<PluginEditorLog>().isNotEmpty &&
          !editor.readTestLogs().entries.any((entry) => entry.message.contains('draft-secret')),
      'live redacted editor logs',
    );
    await editor.run(PluginRunSearch(CatalogSearchInput(query: 'http')));
    _require(editorEvents.last is PluginEditorRunFailed, 'unapproved editor HTTP denied');
    editor.approveNetwork([NetworkHostPattern.tryParse('example.com')!]);
    await editor.run(PluginRunSearch(CatalogSearchInput(query: 'http')));
    _require(editorEvents.last is PluginEditorRunSucceeded, 'explicitly approved real HTTPS');
    final runRevision = editor.snapshot.revision;
    final started = editor.events
        .where((event) => event is PluginEditorLog && event.entry.message == 'started')
        .first;
    final running = editor.run(PluginRunSearch(CatalogSearchInput(query: 'slow')));
    await started.timeout(const Duration(seconds: 60));
    await editor.update(sourceText: '$code\n');
    await editor.cancel();
    await running;
    _require(
      editorEvents.last is PluginEditorRunCancelled && editorEvents.last.revision == runRevision,
      'run snapshot/cancel correlation',
    );
    await editor.clearTestState();
    await editor.run(const PluginRunTitle('state'));
    _require(
      (editorEvents.last as PluginEditorRunSucceeded).value is PluginRunTitleValue,
      'clear test state',
    );
    await editor.update(sourceText: 'invalid source {');
    final invalid = await editor.analyze();
    _require(
      !invalid.valid &&
          invalid.diagnostics.whereType<PackageDiagnostic>().any(
            (diagnostic) => diagnostic.sourceSpan != null,
          ),
      'real syntax span',
    );
    await editor.update(sourceText: code);
    await editor.update(manifestText: _manifest(version: '2.0.0'));
    final update = await app.manager.openZip(await app.authoring.exportZip(project)).prepare();
    _require(update.kind == PluginInstallKind.update, 'update classification');
    final higher = await approve(update);
    _require(higher.reference == first.reference, 'authenticated update identity');
    await editor.update(manifestText: _manifest(version: '0.5.0'));
    final lowerCandidate = await app.manager
        .openZip(await app.authoring.exportZip(project))
        .prepare();
    _require(
      lowerCandidate.kind == PluginInstallKind.downgrade &&
          lowerCandidate.warnings.contains(PluginInstallWarning.downgradeDataCompatibility),
      'downgrade warning',
    );
    final lower = await approve(lowerCandidate);
    _require(
      lower.reference == first.reference &&
          (await app.manager.readSettings(lower.reference)).values['label'] == 'configured',
      'downgrade state continuity',
    );
    final beforeRestart = (await app.catalog.getTitle(
      SourceTitleReference(lower.reference, 'state'),
    ) as SourceSuccess<CatalogTitleDetails>).value.preview.title.values.values.single;
    await editor.close();
    await subscription.cancel();
    stdout.writeln(
      'PASS editor-analysis/typed-run/isolation/logs/http-approval/cancel/spans/update/downgrade',
    );

    final originalPublic = (await signing.readPublicInfo()).publicKey;
    final transfer = await signing.exportPrivateTransfer();
    await close();
    await barrier.close();
    barrier = await _InvocationBarrier.start();
    await open();
    _require(
      (await signing.readPublicInfo()).publicKey == originalPublic,
      'secure signing restart',
    );
    final restored = app.manager.installed.firstWhere(
      (entry) => entry.reference == first.reference,
    );
    _require(
      (await app.catalog.getTitle(
            SourceTitleReference(restored.reference, 'state'),
          ) as SourceSuccess<CatalogTitleDetails>).value.preview.title.values.values.single ==
          beforeRestart,
      'registry/database restart',
    );
    project = await app.authoring.openProject(project.id);
    final other = PluginSigningIdentity(secureStorage: _SecureMemory());
    await signing.importPrivateTransfer(await other.exportPrivateTransfer(), confirmed: true);
    await other.dispose();
    final replacement = await app.manager.openZip(await app.authoring.exportZip(project)).prepare();
    _require(
      replacement.kind == PluginInstallKind.cleanReplacement,
      'signer change requires clean replacement',
    );
    final clean = await approve(
      replacement,
      grants: [NetworkHostPattern.tryParse('barrier.example.com')!],
    );
    _require(
      clean.reference != first.reference &&
          (await app.manager.readSettings(clean.reference)).secretsPresent.isEmpty,
      'new identity/empty secrets',
    );
    _require(
      (await app.catalog.getTitle(
            SourceTitleReference(clean.reference, 'state'),
          ) as SourceSuccess<CatalogTitleDetails>).value.preview.title.values.values.single ==
          'state:null',
      'empty replacement storage',
    );
    await _reject(() => app.manager.uninstall(first.reference), (error) => error is StateError);
    final active = List.generate(8, (_) => app.catalog.openGlobalSearch('held'));
    final activeSessions = [...active];
    try {
      await barrier.waitForEight(clean.reference, active);
      _require(
        active.every(
          (session) =>
              session.states.firstWhere((state) => state.source == clean.reference).loading,
        ),
        'eight held before disable',
      );
      final queued = app.catalog.openGlobalSearch('query');
      activeSessions.add(queued);
      _require(
        queued.states.firstWhere((state) => state.source == clean.reference).loading &&
            barrier.held == 8,
        'ninth queued before disable',
      );
      await app.manager.setEnabled(clean.reference, enabled: false);
      await Future.wait([...active.map(_settle), _settle(queued)]);
      _require(
        activeSessions.every(
          (session) =>
              session.states.firstWhere((state) => state.source == clean.reference).failure != null,
        ),
        'active and queued lifecycle cancellation',
      );
    } finally {
      await Future.wait(activeSessions.map((session) => session.close()))
          .timeout(const Duration(seconds: 5));
    }
    _require(
      await app.catalog.getHome(clean.reference) is SourceFailure<CatalogHome>,
      'disable revokes execution',
    );
    await app.manager.setEnabled(clean.reference, enabled: true);
    await app.manager.uninstall(clean.reference);
    final localCandidate = await app.authoring.prepareInstall(project);
    final localInstalled = await approve(localCandidate);
    _require(
      localInstalled.signer == PluginSignerStatus.unsigned &&
          localInstalled.reference != clean.reference,
      'genuine unsigned local install/new identity',
    );
    await signing.importPrivateTransfer(transfer, confirmed: true);
    _require(
      (await signing.readPublicInfo()).publicKey == originalPublic,
      'private transfer roundtrip',
    );
    final roundtrip = await app.manager.openZip(await app.authoring.exportZip(project)).prepare();
    _require(
      roundtrip.signer == PluginSignerStatus.unknownSigned,
      'signed export normal verification',
    );
    roundtrip.discard();
    stdout.writeln(
      'PASS registry-restart/disable/uninstall/reinstall/clean-signer-replacement/local-install/key-transfer/export-roundtrip',
    );
    final template = Platform.environment['PLUGIN_TEMPLATE_REPOSITORY'];
    if (template != null) {
      final remote = await app.authoring.createFromTemplate(Uri.parse(template));
      editor = app.authoring.openEditor(remote);
      _require((await editor.analyze()).valid, 'real GitHub template materialization');
      await editor.close();
      stdout.writeln('PASS remote-template');
    } else {
      stdout.writeln('NOT_EXERCISED remote-template: explicit repository URI not supplied');
    }
    await close();
    var mode = 'success';
    var streamed = Completer<void>();
    var release = Completer<void>();
    final templateBytes = PluginZipArchive.encode({
      'example-template-main/manifest.json': utf8.encode(_manifest()),
      'example-template-main/index.dart': utf8.encode(code),
      'example-template-main/ignored/manifest.json': utf8.encode('not selected'),
    });
    final transport = await _TemplateServer.start((request) async {
      if (mode == 'redirect') {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(HttpHeaders.locationHeader, '/not-followed');
      } else if (mode == 'oversize') {
        request.response.contentLength = PluginZipArchive.maxInputBytes + 1;
        request.response.add(List<int>.filled(PluginZipArchive.maxInputBytes + 1, 0));
      } else if (mode == 'wrapper') {
        request.response.add(
          PluginZipArchive.encode({
            'example-template-main/manifest.json': utf8.encode(_manifest()),
            'other-root/index.dart': utf8.encode(code),
          }),
        );
      } else if (mode == 'stall') {
        final entered = streamed;
        final held = release;
        request.response.add([80, 75]);
        await request.response.flush();
        entered.complete();
        await held.future;
      } else {
        request.response.add(templateBytes);
      }
      await request.response.close();
    });
    try {
      await HttpOverrides.runWithHttpOverrides(open, transport);
      final repository = Uri.parse('https://github.com/example/example-template.git');
      Future<PluginProject> acquire({PluginCancellationToken? cancellation}) =>
          app.authoring.createFromTemplate(repository, ref: 'main', cancellation: cancellation);
      final remote = await acquire();
      _require(
        transport.requests.single.uri.path == '/example/example-template/zip/main' &&
            transport.requests.single.headers.value(HttpHeaders.hostHeader) ==
                'codeload.github.com',
        'public acquisition constructs the actual HTTPS snapshot request',
      );
      _require(
        remote.manifestText == _manifest() && remote.sourceText == code,
        'public acquisition materializes selected exact manifest and entry',
      );
      final workspace = Directory('${directory.path}/projects/${remote.id}');
      _require(
        workspace.listSync().length == 1 && File('${workspace.path}/draft.json').existsSync(),
        'only the host draft is materialized',
      );
      final acquiredEditor = app.authoring.openEditor(remote);
      _require(
        (await acquiredEditor.analyze()).valid,
        'acquired source passes production inspection',
      );
      await acquiredEditor.close();
      final local = await app.authoring.prepareInstall(remote);
      _require(
        local.signer == PluginSignerStatus.unsigned,
        'template is genuine unsigned project authority',
      );
      local.discard();
      final projectCount = Directory('${directory.path}/projects').listSync().length;
      mode = 'redirect';
      final requestCount = transport.requests.length;
      await _reject(
        acquire,
        (error) =>
            error is PluginPreparationException && error.code == 'project.snapshot_unavailable',
      );
      _require(transport.requests.length == requestCount + 1, 'redirect is not followed');
      mode = 'oversize';
      await _reject(
        acquire,
        (error) => error is PluginZipException && error.failure == PluginZipFailure.tooLarge,
      );
      mode = 'wrapper';
      await _reject(
        acquire,
        (error) => error is PluginPreparationException && error.code == 'project.wrapper_invalid',
      );
      mode = 'stall';
      final cancellation = PluginCancellationController();
      final pending = acquire(cancellation: cancellation.token);
      final cancelled = _reject(
        () => pending,
        (error) => error is PluginPreparationException && error.code == 'project.cancelled',
      );
      await streamed.future.timeout(const Duration(seconds: 5));
      cancellation.cancel();
      await cancelled.timeout(const Duration(seconds: 5));
      release.complete();
      streamed = Completer<void>();
      release = Completer<void>();
      final shutdownWork = acquire();
      final stopped = _reject(
        () => shutdownWork,
        (error) => error is PluginPreparationException && error.code == 'project.cancelled',
      );
      await streamed.future.timeout(const Duration(seconds: 5));
      await app.dispose().timeout(const Duration(seconds: 5));
      await stopped;
      _require(
        Directory('${directory.path}/projects').listSync().length == projectCount,
        'rejection, cancellation and shutdown never publish/materialize another workspace',
      );
      stdout.writeln(
        'PASS public-template-HTTPS/materialization/selection/bounds/redirect/wrapper/cancel/shutdown',
      );
    } finally {
      if (!release.isCompleted) release.complete();
      await transport.close();
    }
    stdout.writeln('SMOKE_OK secure-storage=in-memory-seam sqlite=real runtime=D4rt');
  } finally {
    try {
      await close();
      await directory.delete(recursive: true);
    } finally {
      try {
        await barrier.close();
      } finally {
        HttpOverrides.global = previousHttpOverrides;
      }
    }
  }
  exit(0);
}

Future<void> _settle(SourceSearchSession session) async {
  await session
      .watch()
      .firstWhere((states) => states.every((state) => !state.loading))
      .timeout(const Duration(seconds: 10));
}

void _require(bool condition, String scenario) {
  if (!condition) throw StateError('Smoke failed: $scenario');
}

Future<void> _reject(Future<Object?> Function() operation, bool Function(Object) expected) async {
  try {
    await operation();
  } on Object catch (error) {
    if (expected(error)) return;
    rethrow;
  }
  throw StateError('Expected rejection was not observed');
}

bool _same(List<int> a, List<int> b) =>
    a.length == b.length && List.generate(a.length, (i) => a[i] == b[i]).every((value) => value);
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

// Test trust and socket routing only: production HTTPS URI construction,
// hostname verification, response handling and bounded selection stay intact.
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
        // Rejection and cancellation deliberately abort unfinished responses.
      } on HttpException {
        // Oversized advertised bodies are deliberately not sent.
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

// Real host HTTP operations remain pending until explicit response release.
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
    resolver: (host) async => host == 'barrier.example.com'
        ? [InternetAddress('93.184.216.34')]
        : await InternetAddress.lookup(host),
    connector: (address, port) {
      if (port == 80 && address.address == '93.184.216.34') {
        return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
      }
      return Socket.startConnect(address, port);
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
      // Cancellation deliberately aborts unfinished responses.
    } on HttpException {
      // The invocation may already have been cancelled.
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

final class _FixtureHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = ((_) => 'DIRECT');
}
