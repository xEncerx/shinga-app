part of 'plugin_application.dart';

/// A host-owned workspace handle; manifest flags cannot mint project provenance.
final class PluginProject {
  PluginProject._(this._owner, this.id, this._directory, this._manifest, this._source);

  final PluginAuthoring _owner;
  final Directory _directory;
  String _manifest;
  String _source;
  int _revision = 0;
  Future<void> _writes = Future<void>.value();

  /// Opaque project identity, independent of installation and plugin identities.
  final String id;

  /// Current manifest text, which may intentionally be an invalid editor draft.
  String get manifestText => _manifest;

  /// Current author source text.
  String get sourceText => _source;

  /// Monotonic snapshot revision for this opened workspace.
  int get revision => _revision;

  Future<void> _save() {
    final manifest = _manifest;
    final source = _source;
    final revision = _revision;
    final result = _writes.then(
      (_) => _pluginBoundary(() async {
        final file = File.fromUri(_directory.uri.resolve('draft.json'));
        final temporary = File('${file.path}.pending');
        await temporary.writeAsString(
          jsonEncode({'manifest': manifest, 'source': source, 'revision': revision}),
          flush: true,
        );
        await temporary.rename(file.path);
      }),
    );
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

/// Immutable editor text captured for an analysis/run/install/export operation.
final class PluginEditorSnapshot {
  PluginEditorSnapshot._(PluginProject project)
    : projectId = project.id,
      revision = project.revision,
      manifestText = project.manifestText,
      sourceText = project.sourceText;

  /// Genuine host project identity.
  final String projectId;

  /// Exact captured editor revision.
  final int revision;

  /// Captured manifest text.
  final String manifestText;

  /// Captured author source text.
  final String sourceText;
}

/// Structured non-executing analysis tied to one exact captured revision.
final class PluginAnalysisReport {
  PluginAnalysisReport._(
    this.snapshot,
    this.valid,
    List<PluginDiagnostic> diagnostics,
    List<PluginMethodDescriptor> methods,
  ) : diagnostics = List.unmodifiable(diagnostics),
      methods = List.unmodifiable(methods);

  /// Text revision to which all offsets refer.
  final PluginEditorSnapshot snapshot;

  /// Whether package, profile and source preflight succeeded.
  final bool valid;

  /// Safe diagnostics, including real source ranges where tooling provides them.
  final List<PluginDiagnostic> diagnostics;

  /// Compiled-profile-derived typed methods, empty for an invalid draft.
  final List<PluginMethodDescriptor> methods;
}

/// Typed methods available through an editor; no public string/JSON invocation.
enum PluginSourceMethod {
  /// No parameters; returns ordered home sections or unsupported.
  home,

  /// No parameters; returns typed declarations.
  searchSchema,

  /// Typed fixed inputs; editor pagination state is session-owned.
  search,

  /// One source-local title ID.
  title,

  /// One source-local title ID; returns URL or unsupported.
  initialReadUrl,
}

/// A method descriptor derived from the admitted compiled profile.
final class PluginMethodDescriptor {
  PluginMethodDescriptor._(this.method, this.required, this.returnType, List<String> parameterTypes)
    : parameterTypes = List.unmodifiable(parameterTypes);

  /// Typed application method identity.
  final PluginSourceMethod method;

  /// Whether the profile requires an implementation.
  final bool required;

  /// Author-facing profile return type.
  final String returnType;

  /// Author-facing profile parameter types, never raw invocation routing.
  final List<String> parameterTypes;
}

/// A closed typed editor invocation request.
sealed class PluginRunRequest {
  /// Creates a typed request; continuations are not caller-controlled JSON.
  const PluginRunRequest();
}

/// Runs the optional home operation.
final class PluginRunHome extends PluginRunRequest {
  /// Requests one home snapshot.
  const PluginRunHome();
}

/// Runs the local schema operation.
final class PluginRunSearchSchema extends PluginRunRequest {
  /// Requests one schema snapshot.
  const PluginRunSearchSchema();
}

/// Runs a fixed typed local search flow.
final class PluginRunSearch extends PluginRunRequest {
  /// Captures typed inputs; [loadMore] continues only this editor's same flow.
  const PluginRunSearch(this.input, {this.loadMore = false});

  /// Immutable query and typed local selections.
  final CatalogSearchInput input;

  /// Whether to consume this session's preceding search continuation.
  final bool loadMore;
}

/// Runs source-only title details.
final class PluginRunTitle extends PluginRunRequest {
  /// Uses one source-local title identity.
  const PluginRunTitle(this.titleId);

  /// Source-local title identity.
  final String titleId;
}

/// Runs the optional initial reader URL operation.
final class PluginRunInitialReadUrl extends PluginRunRequest {
  /// Uses one source-local title identity.
  const PluginRunInitialReadUrl(this.titleId);

  /// Source-local title identity.
  final String titleId;
}

/// A typed editor result instead of an SDK DTO or free JSON dispatch payload.
sealed class PluginRunValue {
  /// Creates a typed method result.
  const PluginRunValue();
}

/// Home result retaining source-local order and layout.
final class PluginRunHomeValue extends PluginRunValue {
  /// Captures home metadata.
  const PluginRunHomeValue(this.home);

  /// Validated home value.
  final CatalogHome home;
}

/// Local form declaration result.
final class PluginRunSchemaValue extends PluginRunValue {
  /// Captures a typed schema.
  const PluginRunSchemaValue(this.schema);

  /// Validated declaration value.
  final CatalogSearchSchema schema;
}

/// Search page result without exposing continuation routing authority.
final class PluginRunSearchValue extends PluginRunValue {
  /// Captures items and whether this editor can request another page.
  PluginRunSearchValue(List<CatalogTitlePreview> items, {required this.hasMore})
    : items = List.unmodifiable(items);

  /// Ordered search items.
  final List<CatalogTitlePreview> items;

  /// Whether the editor retains a next continuation.
  final bool hasMore;
}

/// Source title details result.
final class PluginRunTitleValue extends PluginRunValue {
  /// Captures source-only details.
  const PluginRunTitleValue(this.title);

  /// Validated title metadata.
  final CatalogTitleDetails title;
}

/// Initial reader URL result.
final class PluginRunUrlValue extends PluginRunValue {
  /// Captures a validated remote URL.
  const PluginRunUrlValue(this.url);

  /// Initial reader URL.
  final Uri url;
}

/// A revision/run-correlated editor event.
sealed class PluginEditorEvent {
  /// Couples output to its exact captured text revision.
  const PluginEditorEvent(this.revision, this.runId);

  /// Exact source revision.
  final int revision;

  /// Host run identity, absent for explicit analysis events.
  final String? runId;
}

/// Explicit analysis completion, including stale reports without overwriting text.
final class PluginEditorAnalysis extends PluginEditorEvent {
  /// Carries the exact revision and diagnostics.
  PluginEditorAnalysis(this.report) : super(report.snapshot.revision, null);

  /// Captured analysis report.
  final PluginAnalysisReport report;
}

/// One run has captured its immutable input.
final class PluginEditorRunStarted extends PluginEditorEvent {
  /// Associates subsequent output with a stable snapshot.
  PluginEditorRunStarted(this.snapshot, String runId) : super(snapshot.revision, runId);

  /// Captured text unaffected by later edits.
  final PluginEditorSnapshot snapshot;
}

/// A live redacted context.logger entry from the isolated test installation.
final class PluginEditorLog extends PluginEditorEvent {
  /// Correlates diagnostics without exposing secret plaintext.
  const PluginEditorLog(super.revision, super.runId, this.entry);

  /// Host-redacted log entry.
  final PluginLogEntry entry;
}

/// One successful typed editor run.
final class PluginEditorRunSucceeded extends PluginEditorEvent {
  /// Carries one typed result and exact captured environment.
  const PluginEditorRunSucceeded(super.revision, super.runId, this.value, this.environment);

  /// Typed result.
  final PluginRunValue value;

  /// Actual post-admission settings/locale attribution.
  final SourceEnvironment environment;
}

/// One failed or unsupported editor run.
final class PluginEditorRunFailed extends PluginEditorEvent {
  /// Carries a stable failure without raw source exceptions.
  const PluginEditorRunFailed(super.revision, super.runId, this.reason);

  /// Exhaustive unsuccessful outcome retaining its typed source/preparation cause.
  final PluginEditorFailure reason;
}

/// One explicitly cancelled editor run.
final class PluginEditorRunCancelled extends PluginEditorEvent {
  /// Prevents cancelled output being mistaken for a successful result.
  const PluginEditorRunCancelled(super.revision, super.runId, [this.diagnostic]);

  /// Original trusted transport context, absent for local cancellation.
  final SourceDiagnostic? diagnostic;
}

/// One editor run that exceeded its execution deadline.
final class PluginEditorRunTimedOut extends PluginEditorEvent {
  /// Distinguishes timeout from cancellation and provider failure.
  const PluginEditorRunTimedOut(super.revision, super.runId, [this.diagnostic]);

  /// Original trusted execution deadline context.
  final SourceDiagnostic? diagnostic;
}

/// Host-owned project acquisition, editor sessions, local installation and export.
///
/// Application disposal stops admission and cancels/drains project creation,
/// reopening and acquisition before host services close. Cancelled creation
/// removes its incomplete workspace and never publishes a project handle.
final class PluginAuthoring {
  PluginAuthoring._(this._app);

  final PluginApplication _app;
  final Map<String, PluginProject> _projects = {};
  final Map<String, PluginEditorSession> _editors = {};
  final Map<String, Future<PluginProject>> _openings = {};
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  final Map<PluginCancellationController, Future<void>> _operations = {};
  bool _closed = false;
  Directory get _workspaces =>
      Directory.fromUri(_app._persistence.directory.uri.resolve('projects/'));

  /// Creates a real separate workspace from explicit author text, without signing.
  Future<PluginProject> createProject({
    required String manifestText,
    required String sourceText,
  }) => _operate((token) => _createProject(manifestText, sourceText, token));

  Future<PluginProject> _createProject(
    String manifest,
    String source,
    PluginCancellationToken token,
  ) async {
    _checkOperation(token);
    _boundText(manifest, source);
    final id = _app._persistence.newInstallationId();
    final directory = Directory.fromUri(_workspaces.uri.resolve('$id/'));
    try {
      await directory.create(recursive: true);
      _checkOperation(token);
      final project = PluginProject._(this, id, directory, manifest, source);
      await project._save();
      _checkOperation(token);
      _projects[id] = project;
      return project;
    } on Object {
      if (directory.existsSync()) await directory.delete(recursive: true);
      rethrow;
    }
  }

  /// Reopens only a host-owned opaque project directory, not an arbitrary path.
  Future<PluginProject> openProject(String id) {
    _requireOpen();
    if (!isPluginInstallationId(id)) throw ArgumentError('Invalid project identity');
    if (_projects[id] case final project?) return Future.value(project);
    return _openings.putIfAbsent(
      id,
      () => _operate((token) async {
        try {
          final directory = Directory.fromUri(_workspaces.uri.resolve('$id/'));
          final file = File.fromUri(directory.uri.resolve('draft.json'));
          final length = await file.length();
          _checkOperation(token);
          if (length > 4 * 1024 * 1024) {
            throw PluginProjectTooLarge();
          }
          final text = await file.readAsString();
          _checkOperation(token);
          final json = jsonDecode(text) as Map<String, dynamic>;
          final manifest = json['manifest'] as String;
          final source = json['source'] as String;
          _boundText(manifest, source);
          final project = PluginProject._(this, id, directory, manifest, source)
            .._revision = json['revision'] as int;
          _projects[id] = project;
          return project;
        } finally {
          unawaited(_openings.remove(id));
        }
      }),
    );
  }

  /// Acquires a bounded GitHub snapshot with an explicit real repository URI.
  ///
  /// No system Git, default repository, recursive discovery or installed files
  /// are used. Exactly one repository-named wrapper is stripped.
  Future<PluginProject> createFromTemplate(
    Uri repository, {
    String ref = 'HEAD',
    PluginCancellationToken? cancellation,
  }) => _operate((token) async {
    final segments = repository.pathSegments.where((segment) => segment.isNotEmpty).toList();
    if (repository.scheme != 'https' ||
        repository.host != 'github.com' ||
        repository.userInfo.isNotEmpty ||
        repository.hasPort ||
        repository.hasQuery ||
        repository.hasFragment ||
        segments.length != 2 ||
        !segments.every((part) => RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(part)) ||
        !RegExp(r'^[A-Za-z0-9_.-]{1,128}$').hasMatch(ref)) {
      throw ArgumentError('Expected a GitHub repository URI and snapshot ref');
    }
    final owner = segments[0];
    final name = segments[1].endsWith('.git')
        ? segments[1].substring(0, segments[1].length - 4)
        : segments[1];
    final uri = Uri.https('codeload.github.com', '/$owner/$name/zip/$ref');
    final request = await _http.getUrl(uri).timeout(const Duration(seconds: 20));
    if (token.isCancelled) {
      request.abort();
      _checkOperation(token);
    }
    request.followRedirects = false;
    final registration = token.register(request.abort);
    try {
      _checkOperation(token);
      final response = await request.close().timeout(const Duration(seconds: 30));
      final body = StreamIterator(response.timeout(const Duration(seconds: 30)));
      // Start the subscription even for header rejection, so cancellation owns
      // the response socket. Share the first physical cancellation future.
      var next = body.moveNext()..ignore();
      Future<void>? bodyClosure;
      void cancelBody() {
        (bodyClosure ??= body.cancel()).ignore();
      }

      final bodyCancellation = token.register(cancelBody);
      final bytes = BytesBuilder(copy: false);
      try {
        _checkOperation(token);
        if (response.statusCode != HttpStatus.ok) {
          throw PluginTemplateUnavailable(response.statusCode);
        }
        if (response.contentLength > PluginZipArchive.maxInputBytes) {
          throw const PluginArchiveTooLarge();
        }
        while (await next) {
          _checkOperation(token);
          final chunk = body.current;
          if (bytes.length + chunk.length > PluginZipArchive.maxInputBytes) {
            throw const PluginArchiveTooLarge();
          }
          bytes.add(chunk);
          next = body.moveNext()..ignore();
        }
      } finally {
        bodyCancellation.unregister();
        cancelBody();
        await bodyClosure;
      }
      _checkOperation(token);
      final archive = PluginZipArchive.open(bytes.takeBytes());
      final wrappers = archive.files.map((file) => file.split('/').first).toSet();
      if (wrappers.length != 1 ||
          !wrappers.single.startsWith('$name-') ||
          wrappers.single.length <= name.length + 1 ||
          archive.files.any((file) => !file.contains('/'))) {
        throw PluginTemplateWrapperInvalid();
      }
      final wrapper = wrappers.single;
      final manifest = await archive.read(
        '$wrapper/$pluginManifestPath',
        maxBytes: PluginManifestLoader.defaultMaxManifestBytes,
      );
      _checkOperation(token);
      final parsed = const PluginManifestLoader(parser: PluginManifestParser()).decode(manifest);
      if (parsed is! ManifestLoadSuccess) {
        throw PluginManifestRejected(PluginPreparationSubject.project, parsed.diagnostics);
      }
      final code = await archive.read(
        '$wrapper/${parsed.manifest.entry.value}',
        maxBytes: D4rtPluginAdapter.defaultMaxSourceBytes,
      );
      _checkOperation(token);
      return await _createProject(utf8.decode(manifest), utf8.decode(code), token);
    } on Object {
      request.abort();
      rethrow;
    } finally {
      registration.unregister();
    }
  }, cancellation: cancellation);

  /// Opens exactly one isolated editor/test lifetime for this host project.
  PluginEditorSession openEditor(PluginProject project) {
    _requireProject(project);
    if (_editors.containsKey(project.id)) throw StateError('Project already has an open editor');
    final editor = PluginEditorSession._(this, project);
    _editors[project.id] = editor;
    return editor;
  }

  /// Captures unsigned local bytes into the same immutable manager confirmation.
  Future<PluginInstallCandidate> prepareInstall(PluginProject project) {
    _requireProject(project);
    return _app.manager._prepare(_files(PluginEditorSnapshot._(project)), projectId: project.id);
  }

  /// Validates exact captured bytes and signs only deterministic selected-file export.
  Future<Uint8List> exportZip(PluginProject project) => _pluginBoundary(() async {
    _requireProject(project);
    final snapshot = PluginEditorSnapshot._(project);
    final files = _files(snapshot);
    final valid = await _app._inspector.inspect(MemoryPluginPackageReader(files: files));
    if (valid is! ValidPluginPackage) {
      throw PluginContentRejected(PluginPreparationSubject.project, valid.diagnostics);
    }
    final signature = await _app.signingIdentity.sign(
      manifestBytes: files[pluginManifestPath]!,
      entryPath: valid.manifest.entry.value,
      entryBytes: files[valid.manifest.entry.value]!,
    );
    return PluginZipArchive.encode({...files, 'signature.json': signature.toBytes()});
  });

  Map<String, List<int>> _files(PluginEditorSnapshot snapshot) {
    _boundText(snapshot.manifestText, snapshot.sourceText);
    final manifest = utf8.encode(snapshot.manifestText);
    final parsed = const PluginManifestLoader(parser: PluginManifestParser()).decode(manifest);
    if (parsed is! ManifestLoadSuccess) {
      throw PluginManifestRejected(PluginPreparationSubject.project, parsed.diagnostics);
    }
    return {
      pluginManifestPath: manifest,
      parsed.manifest.entry.value: utf8.encode(snapshot.sourceText),
    };
  }

  void _boundText(String manifest, String source) {
    if (utf8.encode(manifest).length > PluginManifestLoader.defaultMaxManifestBytes ||
        utf8.encode(source).length > D4rtPluginAdapter.defaultMaxSourceBytes) {
      throw PluginProjectTooLarge();
    }
  }

  void _requireOpen() {
    if (_closed || _app._closed) throw const SourceClosed();
  }

  void _requireProject(PluginProject project) {
    _requireOpen();
    if (!identical(project._owner, this) || !identical(_projects[project.id], project)) {
      throw StateError('Foreign project provenance');
    }
  }

  Future<T> _operate<T>(
    Future<T> Function(PluginCancellationToken) action, {
    PluginCancellationToken? cancellation,
  }) {
    _requireOpen();
    final controller = PluginCancellationController();
    final finished = Completer<void>();
    _operations[controller] = finished.future;
    final registration = cancellation?.register(controller.cancel);
    return () async {
      try {
        _checkOperation(controller.token);
        final result = await _pluginBoundary(() => action(controller.token));
        _checkOperation(controller.token);
        return result;
      } on TimeoutException {
        _checkOperation(controller.token);
        throw const PluginTemplateDownloadFailed();
      } on SocketException {
        _checkOperation(controller.token);
        throw const PluginTemplateDownloadFailed();
      } on HttpException {
        _checkOperation(controller.token);
        throw const PluginTemplateDownloadFailed();
      } on Object {
        _checkOperation(controller.token);
        rethrow;
      } finally {
        registration?.unregister();
        unawaited(_operations.remove(controller));
        finished.complete();
      }
    }();
  }

  void _checkOperation(PluginCancellationToken token) {
    if (token.isCancelled) throw PluginPreparationCancelled();
  }

  Future<void> _dispose() async {
    _closed = true;
    final operations = _operations.entries.toList(growable: false);
    for (final operation in operations) {
      operation.key.cancel();
    }
    _http.close(force: true);
    await Future.wait([
      ...operations.map((operation) => operation.value),
      ..._editors.values.toList().map((editor) => editor.close()),
      ..._projects.values.map((project) => project._writes),
    ]);
  }
}

/// Owns one editor's revisions, runs, approvals and isolated host test state.
final class PluginEditorSession {
  PluginEditorSession._(this._authoring, this.project)
    : _testId = _authoring._app._persistence.newInstallationId();

  final PluginAuthoring _authoring;

  /// Host-owned workspace edited by this session.
  final PluginProject project;
  final _events = StreamController<PluginEditorEvent>.broadcast(sync: true);
  String _testId;
  final Set<NetworkHostPattern> _approved = {};
  PluginAnalysisReport? _analysis;
  PluginCancellationController? _runCancellation;
  Future<void>? _running;
  Object? _continuation;
  CatalogSearchInput? _searchInput;
  int? _searchRevision;
  bool _closed = false;
  Future<void>? _clearing;
  Future<void>? _closure;

  /// Structured live events; output always carries revision/run identity.
  Stream<PluginEditorEvent> get events => _events.stream;

  /// Latest analysis only when it still describes the current editor text.
  PluginAnalysisReport? get currentAnalysis =>
      _analysis?.snapshot.revision == project.revision ? _analysis : null;

  /// Exact current text snapshot, detached from subsequent edits.
  PluginEditorSnapshot get snapshot => PluginEditorSnapshot._(project);

  /// Updates text and revision immediately, then durably serializes the draft.
  Future<void> update({String? manifestText, String? sourceText}) {
    _requireOpen();
    _authoring._boundText(manifestText ?? project.manifestText, sourceText ?? project.sourceText);
    project._manifest = manifestText ?? project.manifestText;
    project._source = sourceText ?? project.sourceText;
    project._revision++;
    if (manifestText != null) {
      final loaded = const PluginManifestLoader(parser: PluginManifestParser())
          .decode(utf8.encode(manifestText));
      final requested = loaded is ManifestLoadSuccess
          ? loaded.manifest.permissions.network?.hosts ?? const <NetworkHostPattern>[]
          : const <NetworkHostPattern>[];
      _approved.removeWhere(
        (approved) => !requested.any((pattern) => PluginNetworkPolicy.covers(pattern, approved)),
      );
    }
    return project._save();
  }

  /// Explicitly analyzes one snapshot; stale diagnostics cannot replace current text.
  Future<PluginAnalysisReport> analyze() async {
    _requireOpen();
    final captured = snapshot;
    final report = await _analyze(captured);
    if (!_closed) {
      if (project.revision == captured.revision) _analysis = report;
      _events.add(PluginEditorAnalysis(report));
    }
    return report;
  }

  Future<PluginAnalysisReport> _analyze(PluginEditorSnapshot captured) async {
    try {
      final result = await _authoring._app._inspector.inspect(
        MemoryPluginPackageReader(files: _authoring._files(captured)),
      );
      return PluginAnalysisReport._(
        captured,
        result is ValidPluginPackage,
        result.diagnostics,
        result is ValidPluginPackage
            ? _SourceProfileAdapter.descriptors(result.artifact)
            : const [],
      );
    } on PluginPreparationFailure catch (error) {
      return PluginAnalysisReport._(captured, false, error.diagnostics, const []);
    }
  }

  /// Explicitly approves a subset of currently requested test network authority.
  ///
  /// Later permission expansion is never inferred from these approvals. Updates
  /// apply to the next run; a running snapshot retains its admitted authority.
  void approveNetwork(List<NetworkHostPattern> hosts) {
    _requireOpen();
    final files = _authoring._files(snapshot);
    final loaded = const PluginManifestLoader(
      parser: PluginManifestParser(),
    ).decode(files[pluginManifestPath]!) as ManifestLoadSuccess;
    final requested = loaded.manifest.permissions.network?.hosts ?? const <NetworkHostPattern>[];
    if (hosts.any(
      (host) => !requested.any((pattern) => PluginNetworkPolicy.covers(pattern, host)),
    )) {
      throw const PluginPermissionRejected();
    }
    _approved
      ..clear()
      ..addAll(hosts);
  }

  /// Reads isolated typed test settings, never an installed plugin's settings.
  Future<PluginSettingsView> readTestSettings() {
    _requireOpen();
    return _pluginBoundary(
      () => _authoring._app._persistence.readSettings(_testId, _manifest(snapshot)),
    );
  }

  /// Applies existing typed CAS setting semantics only to this editor's test state.
  Future<PluginSettingsView> patchTestSettings({
    required int expectedRevision,
    required List<PluginSettingChange> changes,
  }) {
    _requireOpen();
    return _pluginBoundary(
      () => _authoring._app._persistence.patchSettings(
        _testId,
        _manifest(snapshot),
        expectedRevision: expectedRevision,
        changes: changes,
      ),
    );
  }

  /// Returns isolated redacted logs without accessing installed diagnostics.
  PluginLogView readTestLogs() {
    _requireOpen();
    return _authoring._app._persistence.readLogs(_testId);
  }

  PluginManifest _manifest(PluginEditorSnapshot captured) => (const PluginManifestLoader(
    parser: PluginManifestParser(),
  ).decode(_authoring._files(captured)[pluginManifestPath]!) as ManifestLoadSuccess).manifest;

  /// Starts one typed snapshot run on the production scheduler/isolate/host path.
  Future<void> run(PluginRunRequest request) {
    _requireOpen();
    if (_running != null) throw StateError('An editor run is already active');
    final captured = snapshot;
    final approvals = _approved.toList(growable: false);
    final id = _authoring._app._invocationId();
    final cancellation = PluginCancellationController();
    _runCancellation = cancellation;
    final completion = Completer<void>();
    _running = completion.future;
    _events.add(PluginEditorRunStarted(captured, id));
    unawaited(() async {
      try {
        await _run(captured, id, request, cancellation.token, approvals);
      } on PluginPreparationFailure catch (error) {
        _terminal(captured, id, cancellation.token, PluginEditorPreparationFailure(error));
      } on Object {
        _terminal(captured, id, cancellation.token, const PluginEditorUnexpectedFailure());
      } finally {
        _runCancellation = null;
        _running = null;
        completion.complete();
      }
    }());
    return completion.future;
  }

  Future<void> _run(
    PluginEditorSnapshot captured,
    String id,
    PluginRunRequest request,
    PluginCancellationToken cancellation,
    List<NetworkHostPattern> approvals,
  ) async {
    final app = _authoring._app;
    final files = _authoring._files(captured);
    final inspection = await app._inspector.inspect(MemoryPluginPackageReader(files: files));
    if (inspection is! ValidPluginPackage) {
      throw PluginContentRejected(PluginPreparationSubject.project, inspection.diagnostics);
    }
    if (cancellation.isCancelled) {
      _terminal(captured, id, cancellation, const PluginEditorSourceFailure(SourceCancelled()));
      return;
    }
    final artifact = inspection.artifact;
    final manifest = inspection.manifest;
    final admission = app._host.bindDraft(
      artifact,
      manifest,
      _testId,
      platform: app._platform,
      grantedHosts: approvals,
    );
    final source = SourceReference(pluginId: manifest.id.value, installationId: _testId);
    final digest = await const PluginSigningService().contentDigest(
      manifestBytes: files[pluginManifestPath]!,
      entryPath: manifest.entry.value,
      entryBytes: files[manifest.entry.value]!,
    );
    SourceEnvironment? environment;
    final subscription = app._persistence.watchLogs(_testId).listen((entry) {
      if (!_closed && !cancellation.isCancelled) {
        _events.add(PluginEditorLog(captured.revision, id, entry));
      }
    });
    try {
      Future<PluginInvocationResponse> invoke(
        PluginSourceMethod method,
        Object? params, {
        PluginError? Function(PluginHostSnapshot)? validate,
      }) => app._executor.invoke(
        artifact: artifact,
        invocationId: '$id-${method.name}',
        method: _SourceProfileAdapter.methodName(method),
        params: params,
        limits: PluginInvocationLimits(),
        cancellationToken: cancellation,
        awaitSettlement: true,
        validateEnvironment: (snapshot) {
          environment = SourceEnvironment(
            source: source,
            digest: digest,
            settingsRevision: snapshot.settingsRevision,
            locale: snapshot.locale,
          );
          return validate?.call(snapshot);
        },
      );
      final method = _SourceProfileAdapter.methodForRun(request);
      Object? params;
      if (request case PluginRunTitle(:final titleId) || PluginRunInitialReadUrl(:final titleId)) {
        params = titleId;
      }
      PluginInvocationResponse response;
      if (request is PluginRunSearch) {
        if (request.loadMore &&
            (!identical(_searchInput, request.input) ||
                _searchRevision != captured.revision ||
                _continuation == null)) {
          throw PluginEditorSearchStale();
        }
        if (!request.loadMore) {
          _continuation = null;
          _searchInput = request.input;
          _searchRevision = captured.revision;
        }
        final Object? searchParams;
        try {
          searchParams = _SourceProfileAdapter.encodeSearch(request.input, _continuation);
        } on Object {
          _terminal(
            captured,
            id,
            cancellation,
            const PluginEditorSourceFailure(SearchInputInvalid()),
          );
          return;
        }
        while (true) {
          final schemaResponse = await invoke(PluginSourceMethod.searchSchema, null);
          if (!schemaResponse.isSuccess) {
            final failure = SourceErrorMapper.fromTransport(schemaResponse.error!);
            _terminal(
              captured,
              id,
              cancellation,
              PluginEditorSourceFailure(failure ?? const SearchSchemaUnsupported()),
            );
            return;
          }
          final schemaEnvironment = environment!;
          final _Schema schema;
          try {
            schema = _SourceProfileAdapter.schema(schemaResponse.result);
          } on Object {
            _terminal(
              captured,
              id,
              cancellation,
              const PluginEditorSourceFailure(SourceInvalidResult()),
            );
            return;
          }
          final invalid = _SourceProfileAdapter.validate(schema, request.input, _continuation);
          if (invalid != null) {
            _terminal(
              captured,
              id,
              cancellation,
              PluginEditorSourceFailure(SearchSelectionRejected(invalid)),
            );
            return;
          }
          var environmentChanged = false;
          response = await invoke(
            method,
            searchParams,
            validate: (_) {
              environmentChanged = environment != schemaEnvironment;
              return environmentChanged
                  ? PluginError(
                      category: PluginErrorCategory.hostDenied,
                      code: 'application.validation_rejected',
                    )
                  : null;
            },
          );
          if (!environmentChanged || cancellation.isCancelled) break;
        }
      } else {
        response = await invoke(method, params);
      }
      if (!response.isSuccess) {
        final failure = SourceErrorMapper.fromTransport(response.error!);
        _terminal(
          captured,
          id,
          cancellation,
          failure == null ? const PluginEditorUnsupported() : PluginEditorSourceFailure(failure),
        );
        return;
      }
      final PluginRunValue value;
      try {
        switch (request) {
          case PluginRunHome():
            value = PluginRunHomeValue(_SourceProfileAdapter.home(source, response.result));
          case PluginRunSearchSchema():
            value = PluginRunSchemaValue(_SourceProfileAdapter.schema(response.result).domain);
          case PluginRunSearch():
            final page = _SourceProfileAdapter.page(source, response.result);
            _continuation = page.continuation;
            value = PluginRunSearchValue(page.items, hasMore: page.continuation != null);
          case PluginRunTitle():
            value = PluginRunTitleValue(_SourceProfileAdapter.title(source, response.result));
          case PluginRunInitialReadUrl():
            value = PluginRunUrlValue(_SourceProfileAdapter.initialReadUrl(response.result));
        }
      } on Object {
        _terminal(
          captured,
          id,
          cancellation,
          const PluginEditorSourceFailure(SourceInvalidResult()),
        );
        return;
      }
      if (cancellation.isCancelled) {
        _terminal(captured, id, cancellation, const PluginEditorSourceFailure(SourceCancelled()));
      } else if (!_closed) {
        _events.add(PluginEditorRunSucceeded(captured.revision, id, value, environment!));
      }
    } finally {
      await subscription.cancel();
      await admission.dispose();
    }
  }

  void _terminal(
    PluginEditorSnapshot captured,
    String id,
    PluginCancellationToken cancellation,
    PluginEditorFailure reason,
  ) {
    if (_closed) return;
    _events.add(reason.terminal(captured.revision, id, cancelled: cancellation.isCancelled));
  }

  /// Cancels queued/active interpreted and host work, then awaits physical settlement.
  Future<void> cancel() async {
    _runCancellation?.cancel();
    await _running;
  }

  /// Clears only this editor's test database/logs and resets its pagination flow.
  Future<void> clearTestState() {
    _requireOpen();
    final completion = Completer<void>();
    _clearing = completion.future;
    return _pluginBoundary(() async {
      try {
        await cancel();
        await _authoring._app._persistence.retireTestState(_testId);
        _testId = _authoring._app._persistence.newInstallationId();
        _continuation = null;
        _searchInput = null;
        _searchRevision = null;
      } finally {
        _clearing = null;
        completion.complete();
      }
    });
  }

  /// Cancels/drains the run and removes isolated state before closing event delivery.
  Future<void> close() => _closure ??= _pluginBoundary(_close);

  Future<void> _close() async {
    _closed = true;
    try {
      await cancel();
      await _clearing;
      await _authoring._app._persistence.retireTestState(_testId);
    } finally {
      await project._writes;
      _authoring._editors.remove(project.id);
      unawaited(_events.close());
    }
  }

  void _requireOpen() {
    if (_closed || _authoring._app._closed) throw const SourceClosed();
    if (_clearing != null) throw StateError('Test state is being cleared');
  }
}
