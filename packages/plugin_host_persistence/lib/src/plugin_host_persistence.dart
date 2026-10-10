import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:plugin_host_persistence/src/device_secret_vault.dart';
import 'package:plugin_host_persistence/src/plugin_installation_store.dart';
import 'package:plugin_host_persistence/src/plugin_log_store.dart';
import 'package:plugin_host_persistence/src/plugin_setting_change.dart';
import 'package:plugin_host_persistence/src/plugin_settings_engine.dart';
import 'package:plugin_host_persistence/src/plugin_storage_service.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Host-owned persistence, crypto, installation routing and invocation binding.
final class PluginHostPersistence implements PluginHostCapabilities {
  /// Creates a host service; [currentLocale] is read after invocation admission.
  PluginHostPersistence({
    required this.directory,
    required this.currentLocale,
    FlutterSecureStorage? secureStorage,
  }) : _store = PluginInstallationStore(directory) {
    _vault = DeviceSecretVault(
      directory,
      _store.invalidateSecrets,
      secureStorage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(
              resetOnError: false,
              migrateOnAlgorithmChange: false,
              storageNamespace: 'shinga_plugin_key',
            ),
          ),
    );
    _storage = PluginStorageService(_store);
    _settings = PluginSettingsEngine(_store, _vault, _logs);
  }

  /// Creates the service in app support storage, independently of AppDatabase.
  static Future<PluginHostPersistence> open({
    required LocaleTag Function() currentLocale,
  }) async {
    final directory = Directory(
      path.join((await getApplicationSupportDirectory()).path, 'plugin_host_state'),
    );
    await directory.create(recursive: true);
    final host = PluginHostPersistence(directory: directory, currentLocale: currentLocale);
    await host.finishPendingRecovery();
    return host;
  }

  /// Package-owned plugin files and recovery metadata location.
  final Directory directory;
  final PluginInstallationStore _store;
  late final DeviceSecretVault _vault;
  late final PluginStorageService _storage;
  late final PluginSettingsEngine _settings;

  /// Effective application locale, read synchronously when preparation begins.
  final LocaleTag Function() currentLocale;
  final Map<String, _Binding> _bindings = {};
  final _logs = PluginLogStore();
  bool _disposed = false;

  /// Host binds a trusted installation to an inspected artifact and its manifest.
  void bind(
    PluginExecutableArtifact artifact,
    PluginManifest manifest,
    String installationId, {
    required String platform,
  }) {
    if (_disposed ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(installationId) ||
        artifact.pluginId != manifest.id.value ||
        artifact.pluginVersion != manifest.version.value ||
        artifact.pluginApiVersion != manifest.pluginApiVersion.value ||
        !const {'windows', 'android'}.contains(platform)) {
      throw ArgumentError('Invalid host-owned installation binding');
    }
    _bindings[artifact.pluginId] = _Binding(installationId, manifest, platform, artifact);
  }

  /// Mints a random opaque installation identity without installing a plugin.
  String newInstallationId() {
    final random = Random.secure();
    return List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Explicit confirmed recovery after the OS key is absent or malformed.
  ///
  /// Durable recovery always invalidates installations before rotating the key.
  Future<void> recoverLostKey({required bool confirmed}) {
    if (_disposed) return Future.error(StateError('Persistence is disposed'));
    return _vault.recoverLostKey(confirmed: confirmed);
  }

  /// Completes an interrupted, previously confirmed key recovery.
  Future<void> finishPendingRecovery() {
    if (_disposed) return Future.error(StateError('Persistence is disposed'));
    return _vault.finishPendingRecovery();
  }

  /// Reads host UI settings without executing a plugin entry or revealing secrets.
  Future<PluginSettingsView> readSettings(String installationId, PluginManifest manifest) {
    if (_disposed) return Future.error(StateError('Persistence is disposed'));
    return _settings.read(installationId, manifest);
  }

  /// Atomically applies partial changes only if the expected revision is current.
  ///
  /// Manifest migration completes before comparing revisions, so a conflict
  /// leaves any preceding migration intact but applies none of [changes].
  Future<PluginSettingsView> patchSettings(
    String installationId,
    PluginManifest manifest, {
    required int expectedRevision,
    required List<PluginSettingChange> changes,
  }) {
    if (_disposed) return Future.error(StateError('Persistence is disposed'));
    return _settings.patch(
      installationId,
      manifest,
      expectedRevision: expectedRevision,
      changes: changes,
    );
  }

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) {
    final binding = _bindings[artifact.pluginId];
    if (_disposed ||
        binding == null ||
        !identical(binding.artifact, artifact) ||
        binding.installation.manifest.version.value != artifact.pluginVersion ||
        binding.installation.manifest.pluginApiVersion.value != artifact.pluginApiVersion) {
      return Future<PluginHostSession?>.value();
    }
    final installation = binding.installation;
    final locale = currentLocale();
    return _Session.prepare(
      installation,
      _storage,
      _logs,
      _settings.capture(
        installation.id,
        installation.manifest,
        platform: installation.platform,
        locale: locale,
        cancellationToken: cancellationToken,
      ),
    );
  }

  /// Reads one installation's storage without accepting a plugin-provided identity.
  Future<PluginStorageOutcome> storage(
    String id,
    PluginStorageCommand command,
    PluginCancellationToken? cancellation,
  ) => _storage.execute(id, command, cancellation);

  /// A read-only, redacted host log API for a future UI.
  PluginLogView readLogs(String installationId, {String? level}) =>
      _logs.read(installationId, level: level);

  /// Clears plugin diagnostics and the dropped-entry count.
  void clearLogs(String installationId) => _logs.clear(installationId);

  /// Closes every active database and releases all in-memory diagnostics.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void>? _disposal;

  Future<void> _dispose() async {
    _disposed = true;
    _storage.stop();
    await _settings.dispose();
    await _vault.dispose();
    try {
      await _store.dispose();
    } finally {
      _logs.dispose();
      _bindings.clear();
    }
  }
}

final class _Binding {
  _Binding(String id, PluginManifest manifest, String platform, this.artifact)
    : installation = _BoundInstallation(id, manifest, platform);

  final _BoundInstallation installation;
  final PluginExecutableArtifact artifact;
}

final class _BoundInstallation {
  const _BoundInstallation(this.id, this.manifest, this.platform);

  final String id;
  final PluginManifest manifest;
  final String platform;
}

final class _Session implements PluginHostSession {
  const _Session(this.installation, this.storage, this.logs, this.snapshot);

  static Future<_Session?> prepare(
    _BoundInstallation installation,
    PluginStorageService storage,
    PluginLogStore logs,
    Future<PluginHostSnapshot?> capture,
  ) async {
    final snapshot = await capture;
    return snapshot == null ? null : _Session(installation, storage, logs, snapshot);
  }

  final _BoundInstallation installation;
  final PluginStorageService storage;
  final PluginLogStore logs;
  @override
  final PluginHostSnapshot snapshot;

  @override
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) => storage.execute(installation.id, command, cancellationToken);

  @override
  bool log(PluginHostLog entry, String invocationId, int callId) =>
      _log(entry, invocationId, callId);

  bool _log(PluginHostLog entry, String invocationId, int? callId) => logs.add(
    installation.id,
    installation.manifest.id.value,
    installation.manifest.version.value,
    invocationId,
    entry,
    callId: callId,
  );

  @override
  void dropLogs(int count) => logs.drop(installation.id, count);

  @override
  void capture(String code, String invocationId, [int? callId]) {
    final entry = PluginHostLog.tryCreate(level: PluginHostLogLevel.error, message: code);
    if (entry == null) {
      logs.drop(installation.id, 1);
      return;
    }
    _log(entry, invocationId, callId);
  }
}
