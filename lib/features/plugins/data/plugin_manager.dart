part of 'plugin_application.dart';

/// A non-mutating exact-byte ZIP acquisition operation.
final class PluginPackageOpen implements PluginPackageAcquisition {
  PluginPackageOpen._(this._manager, this._archive);

  final PluginManager _manager;
  PluginZipArchive? _archive;
  PluginInstallCandidate? _candidate;
  var _generation = 0;

  /// Current acquisition state; encrypted decode failures leave retry available.
  @override
  PluginPackageOpenState get state => _archive == null
      ? PluginPackageOpenState.closed
      : _candidate != null
      ? PluginPackageOpenState.candidateReady
      : _archive!.requiresPassword
      ? PluginPackageOpenState.passwordRequired
      : PluginPackageOpenState.ready;

  /// Inspects selected files; password failures are honest retryable ZIP outcomes.
  @override
  Future<PluginInstallCandidate> prepare({String? password}) => _pluginBoundary(() async {
    final archive = _archive;
    final generation = ++_generation;
    _candidate?.discard();
    _candidate = null;
    if (archive == null) throw PluginPreparationCancelled();
    if (archive.requiresPassword && password == null) {
      throw const PluginArchivePasswordRequired();
    }
    final manifestBytes = await archive.read(
      pluginManifestPath,
      maxBytes: PluginManifestLoader.defaultMaxManifestBytes,
      password: password,
    );
    final loaded = const PluginManifestLoader(parser: PluginManifestParser()).decode(manifestBytes);
    if (loaded is! ManifestLoadSuccess) {
      throw PluginManifestRejected(PluginPreparationSubject.package, loaded.diagnostics);
    }
    final entry = loaded.manifest.entry.value;
    final entryBytes = await archive.read(
      entry,
      maxBytes: D4rtPluginAdapter.defaultMaxSourceBytes,
      password: password,
    );
    final signature = archive.files.contains('signature.json')
        ? await archive.read('signature.json', maxBytes: 4 * 1024, password: password)
        : null;
    final candidate = await _manager._prepare({
      pluginManifestPath: manifestBytes,
      entry: entryBytes,
      'signature.json': ?signature,
    });
    if (_archive == null || generation != _generation) {
      throw PluginPreparationCancelled();
    }
    _candidate = candidate;
    return candidate;
  });

  /// Cancels/discards the operation without changing any installed state.
  @override
  void close() {
    _generation++;
    _archive = null;
    _candidate?.discard();
    _candidate = null;
  }
}

/// An immutable confirmation candidate bound to exact bytes and expected state.
final class PluginInstallCandidate implements PluginInstallDecision {
  PluginInstallCandidate._(
    this._manager,
    this._files,
    this._valid,
    this._signature,
    this._digest,
    this._projectId,
    this._expected,
    this.kind,
    List<PluginInstallWarning> warnings,
    List<NetworkHostPattern> expandedHosts,
  ) : warnings = List.unmodifiable(warnings),
      expandedHosts = List.unmodifiable(expandedHosts);

  final PluginManager _manager;
  final Map<String, List<int>> _files;
  final ValidPluginPackage _valid;
  final PluginSignatureVerification _signature;
  final String _digest;
  final String? _projectId;
  final _Installed? _expected;
  bool _consumed = false;

  /// Inspected immutable manifest.
  @override
  PluginManifest get manifest => _valid.manifest;

  /// Comparison with the exact expected installation state.
  @override
  final PluginInstallKind kind;

  /// Warnings the confirmation must explicitly acknowledge.
  @override
  final List<PluginInstallWarning> warnings;

  /// New requested authority not covered by the old approvals.
  @override
  final List<NetworkHostPattern> expandedHosts;

  /// Cryptographically verified classification, never manifest-supplied trust.
  @override
  PluginSignerStatus get signer => _signature.status;

  /// Authenticated signing key, absent for genuine unsigned local projects.
  @override
  String? get signerKey => switch (_signature) {
    PluginAuthenticatedSignature(:final publicKey) => publicKey,
    _ => null,
  };

  /// Current installation captured at preparation, if any.
  @override
  InstalledPlugin? get previous => _expected?.descriptor;

  /// Discards authority without any persistence or activation effect.
  @override
  void discard() {
    _consumed = true;
  }
}

/// Owns per-plugin durable lifecycle, immutable confirmations and UI-safe settings.
final class PluginManager implements PluginManagerApi {
  PluginManager._(this._app);

  final PluginApplication _app;
  final Map<String, _Installed> _installed = {};
  final List<PluginRestoreFailure> _restoreFailures = [];
  final Map<String, Future<void>> _tails = {};
  final _changes = StreamController<List<InstalledPlugin>>.broadcast(sync: true);
  bool _closed = false;

  /// Current descriptors without raw artifacts, databases or invocation dispatch.
  @override
  List<InstalledPlugin> get installed =>
      List.unmodifiable(_installed.values.map((entry) => entry.descriptor));

  /// Safe per-record manifest rejections from startup restoration.
  @override
  List<PluginRestoreFailure> get restoreFailures => List.unmodifiable(_restoreFailures);

  /// Emits a current snapshot followed by every committed installation change.
  @override
  Stream<List<InstalledPlugin>> watchInstalled() => Stream.multi((events) {
    final subscription = _changes.stream.listen(
      events.addSync,
      onError: events.addErrorSync,
      onDone: events.closeSync,
    );
    events
      ..addSync(installed)
      ..onCancel = subscription.cancel;
  });

  /// Captures bounded exact ZIP bytes; opening alone never changes installations.
  @override
  PluginPackageOpen openZip(List<int> bytes) {
    _requireOpen();
    try {
      return PluginPackageOpen._(this, PluginZipArchive.open(bytes));
    } on PluginZipException catch (error, stack) {
      Error.throwWithStackTrace(_expectedPluginFailure(error)!, stack);
    }
  }

  Future<void> _restore() async {
    for (final record in _app._persistence.registry.entries) {
      final files = await _app._persistence.registry.readSnapshot(record);
      final _VerifiedPackage verified;
      try {
        verified = await _verify(files, projectId: record.projectId);
      } on PluginManifestRejected catch (error) {
        _restoreFailures.add(
          PluginRestoreFailure(
            SourceReference(pluginId: record.pluginId, installationId: record.installationId),
            error.diagnostics.map((diagnostic) => diagnostic.code).toList(growable: false),
          ),
        );
        continue;
      }
      final verification = verified.signature;
      final key = verification is PluginAuthenticatedSignature ? verification.publicKey : null;
      if (verified.manifest.id.value != record.pluginId ||
          verified.digest != record.digest ||
          key != record.signerKey ||
          (record.projectId == null && key == null)) {
        throw PluginInstallationSnapshotInvalid();
      }
      final inspection = verified.inspection;
      final entry = _Installed(
        _app,
        record,
        verified.manifest,
        inspection is ValidPluginPackage ? inspection : null,
        verification.status,
      );
      _installed[record.pluginId] = entry;
      await entry.refresh();
      if (record.enabled) entry.bind();
    }
  }

  Future<_VerifiedPackage> _verify(Map<String, List<int>> files, {String? projectId}) async {
    final owned = {for (final entry in files.entries) entry.key: Uint8List.fromList(entry.value)};
    final signature = owned.remove('signature.json');
    final reader = MemoryPluginPackageReader(files: owned);
    final loaded = await const PluginManifestLoader(parser: PluginManifestParser()).load(reader);
    if (loaded is! ManifestLoadSuccess) {
      throw PluginManifestRejected(PluginPreparationSubject.package, loaded.diagnostics);
    }
    final manifest = loaded.manifest;
    final entryBytes = await reader.readBytes(
      manifest.entry.value,
      maxBytes: D4rtPluginAdapter.defaultMaxSourceBytes,
    );
    final verification = await const PluginSigningService().verify(
      manifestBytes: owned[pluginManifestPath]!,
      entryPath: manifest.entry.value,
      entryBytes: entryBytes,
      signatureBytes: projectId == null ? signature : null,
      trustedKeys: productionTrustedPluginKeys,
    );
    if (projectId == null && verification is! PluginAuthenticatedSignature) {
      throw PluginSignatureRejected();
    }
    final digest = await const PluginSigningService().contentDigest(
      manifestBytes: owned[pluginManifestPath]!,
      entryPath: manifest.entry.value,
      entryBytes: entryBytes,
    );
    final inspection = await _app._inspector.inspect(reader);
    if (projectId == null && signature != null) owned['signature.json'] = signature;
    return _VerifiedPackage(Map.unmodifiable(owned), manifest, inspection, verification, digest);
  }

  Future<PluginInstallCandidate> _prepare(Map<String, List<int>> files, {String? projectId}) =>
      _pluginBoundary(() async {
        _requireOpen();
        final verified = await _verify(files, projectId: projectId);
        final inspection = verified.inspection;
        if (inspection is! ValidPluginPackage) {
          throw PluginContentRejected(PluginPreparationSubject.package, inspection.diagnostics);
        }
        final manifest = verified.manifest;
        if (_restoreFailures.any((failure) => failure.reference.pluginId == manifest.id.value)) {
          throw PluginInstallationSnapshotInvalid();
        }
        final verification = verified.signature;
        final digest = verified.digest;
        final old = _installed[manifest.id.value];
        final sameAuthority =
            old != null &&
            (verification is PluginAuthenticatedSignature
                ? old.record.signerKey == verification.publicKey
                : projectId != null &&
                      old.record.signerKey == null &&
                      old.record.projectId == projectId);
        final comparison = old == null ? 0 : manifest.version.compareTo(old.manifest.version);
        final kind = old == null
            ? PluginInstallKind.fresh
            : !sameAuthority
            ? PluginInstallKind.cleanReplacement
            : old.record.digest == digest
            ? PluginInstallKind.duplicate
            : comparison > 0
            ? PluginInstallKind.update
            : comparison < 0
            ? PluginInstallKind.downgrade
            : PluginInstallKind.samePrecedence;
        final grants = old?.descriptor.grantedHosts ?? const <NetworkHostPattern>[];
        final expanded = (manifest.permissions.network?.hosts ?? const <NetworkHostPattern>[])
            .where(
              (requested) =>
                  !grants.any((approved) => PluginNetworkPolicy.covers(approved, requested)),
            )
            .toList();
        return PluginInstallCandidate._(
          this,
          verified.files,
          inspection,
          verification,
          digest,
          projectId,
          old,
          kind,
          [
            if (verification.status == PluginSignerStatus.unknownSigned)
              PluginInstallWarning.unknownSigner,
            if (kind == PluginInstallKind.downgrade)
              PluginInstallWarning.downgradeDataCompatibility,
            if (kind == PluginInstallKind.samePrecedence)
              PluginInstallWarning.samePrecedenceReplacement,
            if (kind == PluginInstallKind.cleanReplacement) PluginInstallWarning.differentAuthority,
            if (old != null && expanded.isNotEmpty) PluginInstallWarning.expandedNetworkPermission,
          ],
          expanded,
        );
      });

  /// Commits an explicit decision only while its captured installation is current.
  @override
  Future<InstalledPlugin> install(
    PluginInstallDecision candidate, {
    required List<NetworkHostPattern> grantedHosts,
    required Set<PluginInstallWarning> acknowledgedWarnings,
    bool cleanReplacement = false,
  }) {
    if (candidate is! PluginInstallCandidate) {
      throw const PluginInstallDecisionStale();
    }
    final grants = List<NetworkHostPattern>.unmodifiable(grantedHosts);
    final warnings = Set<PluginInstallWarning>.of(acknowledgedWarnings);
    return _serial(candidate.manifest.id.value, () async {
      if (!identical(candidate._manager, this) ||
          candidate._consumed ||
          !identical(_installed[candidate.manifest.id.value], candidate._expected)) {
        throw const PluginInstallDecisionStale();
      }
      if (candidate.kind == PluginInstallKind.duplicate) {
        candidate._consumed = true;
        return candidate._expected!.descriptor;
      }
      if (!warnings.containsAll(candidate.warnings) ||
          (candidate.kind == PluginInstallKind.cleanReplacement && !cleanReplacement)) {
        throw const PluginInstallConfirmationRequired();
      }
      final requested =
          candidate.manifest.permissions.network?.hosts ?? const <NetworkHostPattern>[];
      if (grants.any(
        (grant) => !requested.any((pattern) => PluginNetworkPolicy.covers(pattern, grant)),
      )) {
        throw const PluginPermissionRejected();
      }
      final old = candidate._expected;
      final preserve = old != null && candidate.kind != PluginInstallKind.cleanReplacement;
      final record = PluginRegistryEntry(
        pluginId: candidate.manifest.id.value,
        installationId: preserve
            ? old.record.installationId
            : _app._persistence.newInstallationId(),
        snapshotId: _app._persistence.newInstallationId(),
        digest: candidate._digest,
        enabled: old?.record.enabled ?? true,
        origin: candidate._projectId == null ? 'imported' : 'localProject',
        signerKey: candidate._signature is PluginAuthenticatedSignature
            ? candidate._signature.publicKey
            : null,
        projectId: candidate._projectId,
        grantedHosts: grants.map((pattern) => pattern.toString()).toList(),
      );
      await old?.stop();
      final entry = _Installed(
        _app,
        record,
        candidate.manifest,
        candidate._valid,
        candidate.signer,
      );
      try {
        await _app._persistence.registry.activate(record, candidate._files);
        _installed[record.pluginId] = entry;
        candidate._consumed = true;
        await entry.refresh();
        if (record.enabled) entry.bind();
      } on Object {
        // The durable commit may have succeeded before cleanup failed. Do not
        // resurrect old authority; recovery owns the next activation attempt.
        if (_app._persistence.registry.entries.any(
          (item) => item.snapshotId == record.snapshotId,
        )) {
          _installed[record.pluginId] = entry;
          if (!preserve && old != null) {
            _app._persistence.retireLogs(old.record.installationId);
          }
        } else if (old != null) {
          old.restart();
        }
        _emit();
        rethrow;
      }
      if (!preserve && old != null) _app._persistence.retireLogs(old.record.installationId);
      _app._catalog._invalidate(record.pluginId);
      _emit();
      return entry.descriptor;
    });
  }

  /// Changes enablement after revoking and draining pending/active invocation work.
  @override
  Future<void> setEnabled(SourceReference reference, {required bool enabled}) =>
      _serial(reference.pluginId, () async {
        final old = _resolve(reference);
        if (old.record.enabled == enabled) return;
        await old.stop();
        final record = old.withEnabled(enabled);
        final entry = _Installed(_app, record, old.manifest, old.valid, old.signer);
        try {
          final files = await _app._persistence.registry.readSnapshot(old.record);
          await _app._persistence.registry.activate(record, files);
          _installed[reference.pluginId] = entry;
          await entry.refresh();
          if (enabled) entry.bind();
        } on Object {
          if (_app._persistence.registry.entries.any((item) => identical(item, record))) {
            _installed[reference.pluginId] = entry;
          } else {
            old.restart();
          }
          _emit();
          rethrow;
        }
        _app._catalog._invalidate(reference.pluginId);
        _emit();
      });

  /// Removes authority, drains work and completes physical package-owned cleanup.
  @override
  Future<void> uninstall(SourceReference reference) => _serial(reference.pluginId, () async {
    final rejected = _restoreFailures.where((failure) => failure.reference == reference);
    if (rejected.isNotEmpty) {
      try {
        await _app._persistence.registry.remove(reference.pluginId, reference.installationId);
      } finally {
        if (!_app._persistence.registry.entries.any(
          (record) => record.pluginId == reference.pluginId,
        )) {
          _restoreFailures.removeWhere((failure) => failure.reference == reference);
          _app._persistence.retireLogs(reference.installationId);
          _app._catalog._invalidate(reference.pluginId);
          _emit();
        }
      }
      return;
    }
    final entry = _resolve(reference);
    await entry.stop();
    try {
      await _app._persistence.registry.remove(reference.pluginId, reference.installationId);
    } finally {
      if (!_app._persistence.registry.entries.any(
        (record) => record.pluginId == reference.pluginId,
      )) {
        _installed.remove(reference.pluginId);
        _app._persistence.retireLogs(reference.installationId);
        _app._catalog._invalidate(reference.pluginId);
        _emit();
      } else {
        entry.restart();
      }
    }
  });

  /// Reads masked settings through the current host-owned manifest, without execution.
  @override
  Future<PluginSettingsView> readSettings(SourceReference reference) =>
      _serial(reference.pluginId, () {
        final entry = _resolve(reference);
        return _app._persistence.readSettings(reference.installationId, entry.manifest);
      });

  /// Acknowledges reconciliation feedback after the settings UI presents it.
  @override
  Future<void> acknowledgeSettingsMigration(SourceReference reference, int revision) =>
      _serial(reference.pluginId, () async {
        _resolve(reference);
        _app._persistence.acknowledgeSettingsMigration(reference.installationId, revision);
      });

  /// Applies typed partial CAS changes; admitted provider calls keep their snapshot.
  @override
  Future<PluginSettingsView> patchSettings(
    SourceReference reference, {
    required int expectedRevision,
    required List<PluginSettingChange> changes,
  }) {
    final captured = changes
        .map(
          (change) => switch (change) {
            SetPluginSetting(:final id, :final value) => SetPluginSetting(
              id,
              value is List ? List<Object?>.unmodifiable(value) : value,
            ),
            RemovePluginSetting() || ReplacePluginSecret() => change,
          },
        )
        .toList(growable: false);
    return _serial(reference.pluginId, () async {
      final entry = _resolve(reference);
      final view = await _app._persistence.patchSettings(
        reference.installationId,
        entry.manifest,
        expectedRevision: expectedRevision,
        changes: captured,
      );
      await entry.refresh();
      _emit();
      return view;
    });
  }

  /// Reads only the current installation's redacted diagnostics.
  @override
  PluginLogView readLogs(SourceReference reference, {String? level}) {
    _resolve(reference);
    return _app._persistence.readLogs(reference.installationId, level: level);
  }

  /// Observes live redacted diagnostics for the current concrete installation.
  @override
  Stream<PluginLogEntry> watchLogs(SourceReference reference) {
    _resolve(reference);
    return _app._persistence.watchLogs(reference.installationId);
  }

  /// Clears diagnostics without exposing secret redaction vocabulary.
  @override
  void clearLogs(SourceReference reference) {
    _resolve(reference);
    _app._persistence.clearLogs(reference.installationId);
  }

  _Installed _resolve(SourceReference reference) {
    _requireOpen();
    final entry = _installed[reference.pluginId];
    if (entry == null || entry.record.installationId != reference.installationId) {
      throw const SourceStaleInstallation();
    }
    return entry;
  }

  void _requireOpen() {
    if (_closed || _app._closed) throw const SourceClosed();
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(installed);
  }

  Future<T> _serial<T>(String id, Future<T> Function() action) {
    _requireOpen();
    final result = (_tails[id] ?? Future<void>.value()).then((_) => _pluginBoundary(action));
    final tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _tails[id] = tail;
    unawaited(
      tail.then((_) {
        if (identical(_tails[id], tail)) unawaited(_tails.remove(id));
      }),
    );
    return result;
  }

  Future<void> _dispose() async {
    _closed = true;
    await Future.wait(_tails.values);
    try {
      await Future.wait(_installed.values.map((entry) => entry.stop()));
    } finally {
      await _changes.close();
    }
  }
}

final class _Installed {
  _Installed(this.app, this.record, this.manifest, this.valid, this.signer)
    : execution = valid == null ? null : _ExecutionOwner(app, valid.artifact) {
    _descriptor = _describe(PluginReadiness.configurationRequired);
  }

  final PluginApplication app;
  final PluginRegistryEntry record;
  final PluginManifest manifest;
  final ValidPluginPackage? valid;
  final PluginSignerStatus signer;
  _ExecutionOwner? execution;
  late InstalledPlugin _descriptor;
  int? settingsRevision;
  InstalledPlugin get descriptor => _descriptor;

  InstalledPlugin _describe(PluginReadiness readiness) => InstalledPlugin(
    reference: SourceReference(pluginId: record.pluginId, installationId: record.installationId),
    manifest: manifest,
    digest: record.digest,
    origin: record.projectId == null ? PluginOrigin.imported : PluginOrigin.localProject,
    signer: signer,
    signerKey: record.signerKey,
    enabled: record.enabled,
    readiness: valid == null
        ? PluginReadiness.incompatible
        : !record.enabled
        ? PluginReadiness.disabled
        : readiness,
    grantedHosts: record.grantedHosts.map((value) => NetworkHostPattern.tryParse(value)!).toList(),
  );

  Future<void> refresh() async {
    if (valid == null) {
      _descriptor = _describe(PluginReadiness.incompatible);
      return;
    }
    final view = await app._persistence.readSettings(record.installationId, manifest);
    settingsRevision = view.revision;
    final missing = view.definitions.any(
      (definition) =>
          definition.required &&
          (definition.kind == PluginSettingKind.secret
              ? !view.secretsPresent.contains(definition.id)
              : view.values[definition.id] == null),
    );
    _descriptor = _describe(
      missing ? PluginReadiness.configurationRequired : PluginReadiness.ready,
    );
  }

  void bind() {
    final artifact = valid?.artifact;
    if (artifact != null) {
      app._host.bind(
        artifact,
        manifest,
        record.installationId,
        platform: app._platform,
        grantedHosts: descriptor.grantedHosts,
      );
    }
  }

  Future<void> stop() async {
    await Future.wait([
      if (execution != null) execution!.stop(),
      app._persistence.bindings.unbind(record.pluginId),
    ]);
  }

  void restart() {
    final artifact = valid?.artifact;
    execution = artifact == null ? null : _ExecutionOwner(app, artifact);
    if (record.enabled) bind();
  }

  PluginRegistryEntry withEnabled(bool enabled) => PluginRegistryEntry(
    pluginId: record.pluginId,
    installationId: record.installationId,
    snapshotId: record.snapshotId,
    digest: record.digest,
    enabled: enabled,
    origin: record.origin,
    signerKey: record.signerKey,
    projectId: record.projectId,
    grantedHosts: record.grantedHosts,
  );
}

final class _VerifiedPackage {
  const _VerifiedPackage(this.files, this.manifest, this.inspection, this.signature, this.digest);

  final Map<String, List<int>> files;
  final PluginManifest manifest;
  final PluginPackageInspection inspection;
  final PluginSignatureVerification signature;
  final String digest;
}
