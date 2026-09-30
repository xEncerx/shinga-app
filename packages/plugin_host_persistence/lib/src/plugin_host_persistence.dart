import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_host_persistence/src/plugin_log_store.dart';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

part 'package:plugin_host_persistence/src/plugin_settings_dao.dart';
part 'package:plugin_host_persistence/src/plugin_storage_dao.dart';

typedef _InstallationDatabase = ({
  PluginDatabase db,
  _PluginSettingsDao settings,
  _PluginStorageDao storage,
});

/// A deliberate settings change, including a secret replacement without a secret read API.
sealed class PluginSettingChange {
  /// Creates a change.
  const PluginSettingChange(this.id);

  /// Declared setting identifier.
  final String id;
}

/// Stores a validated ordinary setting.
final class SetPluginSetting extends PluginSettingChange {
  /// Creates a set change.
  const SetPluginSetting(super.id, this.value);

  /// The ordinary setting value.
  final Object value;
}

/// Unsets an optional setting.
final class RemovePluginSetting extends PluginSettingChange {
  /// Creates a remove change.
  const RemovePluginSetting(super.id);
}

/// Encrypts and replaces one secret.
final class ReplacePluginSecret extends PluginSettingChange {
  /// Creates a secret replacement.
  const ReplacePluginSecret(super.id, this.value);

  /// Plaintext used only during the host-owned encryption operation.
  final String value;
}

/// Definitions and ordinary values for a future host UI, without secret plaintext.
final class PluginSettingsView {
  /// Creates a non-sensitive immutable settings view.
  PluginSettingsView(
    List<PluginSettingDefinition> definitions,
    Map<String, Object?> values,
    Set<String> secrets,
    this.revision,
    Set<String> migrated,
  ) : definitions = List.unmodifiable(definitions),
      values = Map.unmodifiable(values),
      secretsPresent = Set.unmodifiable(secrets),
      migratedIds = Set.unmodifiable(migrated);

  /// Manifest declarations in original order.
  final List<PluginSettingDefinition> definitions;

  /// Ordinary saved or default values.
  final Map<String, Object?> values;

  /// IDs of configured secrets; never secret contents.
  final Set<String> secretsPresent;

  /// Settings compare-and-swap revision.
  final int revision;

  /// IDs whose saved values were changed by local manifest migration.
  final Set<String> migratedIds;
}

/// A revision conflict prevents the patch's requested settings and secret changes.
final class PluginSettingsConflict implements Exception {
  /// Creates a conflict outcome.
  const PluginSettingsConflict();
}

/// A key that was initialized but is unavailable or permanently lost.
final class PluginKeyUnavailable implements Exception {
  /// Creates a fail-closed key outcome.
  const PluginKeyUnavailable();
}

/// A settings mutation or completed snapshot missing a required valid value.
final class PluginSettingsInvalid implements Exception {
  /// Creates an invalid-setting outcome.
  const PluginSettingsInvalid();
}

/// Host-owned persistence, crypto, installation routing and invocation binding.
final class PluginHostPersistence implements PluginHostCapabilities {
  /// Creates a host service; [currentLocale] is read after invocation admission.
  PluginHostPersistence({
    required this.directory,
    required this.currentLocale,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(
               resetOnError: false,
               migrateOnAlgorithmChange: false,
               storageNamespace: 'shinga_plugin_key',
             ),
           );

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
  final FlutterSecureStorage _secureStorage;

  /// Effective application locale, read when each worker snapshot is made.
  final LocaleTag Function() currentLocale;
  final Map<String, Future<_InstallationDatabase>> _open = {};
  final Map<String, Future<void>> _closing = {};
  final Map<String, Timer> _idle = {};
  final Map<String, _Binding> _bindings = {};
  final Map<String, Future<void>> _writeLocks = {};
  final _logs = PluginLogStore();
  static const _keyName = 'plugin_device_key_v1';
  bool _disposed = false;

  File get _initialized => File(path.join(directory.path, 'key_initialized'));
  File get _recovering => File(path.join(directory.path, 'recovery_pending'));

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

  File _file(String id) => File(path.join(directory.path, 'plugin_$id.sqlite'));

  Future<_InstallationDatabase> _db(String id) {
    if (_disposed || !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw StateError('Invalid installation');
    }
    _idle.remove(id)?.cancel();
    return _open.putIfAbsent(id, () async {
      final priorClose = _closing[id];
      if (priorClose != null) await priorClose;
      await directory.create(recursive: true);
      final db = PluginDatabase(
        _file(id),
        interceptor: Zone.current[#pluginHostStorageTransaction] as QueryInterceptor?,
      );
      try {
        final settings = _PluginSettingsDao(db);
        await settings.ensureReady();
        return (db: db, settings: settings, storage: _PluginStorageDao(db));
      } on Object {
        await db.close();
        unawaited(_open.remove(id));
        rethrow;
      }
    });
  }

  Future<T> _serial<T>(String id, Future<T> Function() action) async {
    final previous = _writeLocks[id];
    final finished = Completer<void>();
    _writeLocks[id] = finished.future;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      finished.complete();
      if (identical(_writeLocks[id], finished.future)) {
        await _writeLocks.remove(id);
        if (_open.containsKey(id)) _scheduleIdle(id);
      }
    }
  }

  void _scheduleIdle(String id) {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) return;
    _idle.remove(id)?.cancel();
    _idle[id] = Timer(const Duration(minutes: 2), () {
      _idle.remove(id);
      if (_writeLocks.containsKey(id) || _disposed) return;
      final open = _open.remove(id);
      if (open == null) return;
      final closing = open.then((handle) => handle.db.close());
      _closing[id] = closing;
      unawaited(
        closing.whenComplete(() async {
          if (identical(_closing[id], closing)) await _closing.remove(id);
        }),
      );
    });
  }

  Future<Uint8List> _key({required bool create}) async {
    if (_recovering.existsSync()) throw const PluginKeyUnavailable();
    final String? stored;
    try {
      stored = await _secureStorage.read(key: _keyName);
    } on Object {
      throw const PluginKeyUnavailable();
    }
    if (stored != null) {
      final key = _decodeDeviceKey(stored);
      if (key != null) return key;
      throw const PluginKeyUnavailable();
    }
    if (_initialized.existsSync() || !create) throw const PluginKeyUnavailable();
    await directory.create(recursive: true);
    await _initialized.writeAsString('v1', flush: true);
    final generated = Uint8List.fromList(List.generate(32, (_) => Random.secure().nextInt(256)));
    try {
      await _secureStorage.write(key: _keyName, value: base64Encode(generated));
    } on Object {
      throw const PluginKeyUnavailable();
    }
    return generated;
  }

  Uint8List? _decodeDeviceKey(String encoded) {
    try {
      final bytes = base64Decode(encoded);
      return bytes.length == 32 ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  Future<Uint8List> _seal(String id, String setting, String value) async {
    final key = await _key(create: true);
    final nonce = List<int>.generate(12, (_) => Random.secure().nextInt(256));
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(value),
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: utf8.encode('$id:$setting'),
    );
    return Uint8List.fromList([...box.nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  Future<String> _unseal(String id, String setting, Uint8List sealed) async {
    final key = await _key(create: false);
    if (sealed.length < 28) throw const PluginKeyUnavailable();
    try {
      final box = SecretBox(
        sealed.sublist(12, sealed.length - 16),
        nonce: sealed.sublist(0, 12),
        mac: Mac(sealed.sublist(sealed.length - 16)),
      );
      return utf8.decode(
        await AesGcm.with256bits().decrypt(
          box,
          secretKey: SecretKey(key),
          aad: utf8.encode('$id:$setting'),
        ),
      );
    } on Object {
      throw const PluginKeyUnavailable();
    }
  }

  /// Explicit confirmed recovery after the OS key is absent or malformed.
  ///
  /// Once the durable marker exists, every restart must finish invalidation first.
  Future<void> recoverLostKey({required bool confirmed}) async {
    if (!confirmed) throw ArgumentError('Explicit confirmation is required');
    await _serial('recovery', () async {
      await directory.create(recursive: true);
      if (!_recovering.existsSync()) {
        if (!_initialized.existsSync()) throw const PluginKeyUnavailable();
        final String? stored;
        try {
          stored = await _secureStorage.read(key: _keyName);
        } on Object {
          throw const PluginKeyUnavailable();
        }
        if (stored != null && _decodeDeviceKey(stored) != null) {
          throw const PluginKeyUnavailable();
        }
        await _recovering.writeAsString('v1', flush: true);
      }
      // Recovery is idempotent: a crash before this loop finishes leaves the marker.
      await for (final entity in directory.list()) {
        if (entity is! File ||
            !RegExp(r'^plugin_[a-f0-9]{32}\.sqlite$').hasMatch(path.basename(entity.path))) {
          continue;
        }
        final id = path.basename(entity.path).substring(7, 39);
        await _serial(id, () async {
          final db = await _db(id);
          await db.settings.deleteSecrets();
        });
      }
      try {
        await _secureStorage.delete(key: _keyName);
        final generated = List<int>.generate(32, (_) => Random.secure().nextInt(256));
        await _secureStorage.write(key: _keyName, value: base64Encode(generated));
      } on Object {
        throw const PluginKeyUnavailable();
      }
      await _recovering.delete();
    });
  }

  /// Completes an interrupted, previously confirmed key recovery.
  Future<void> finishPendingRecovery() async {
    if (_recovering.existsSync()) await recoverLostKey(confirmed: true);
  }

  Object? _default(PluginSettingDefinition definition) => switch (definition) {
    TextPluginSettingDefinition(:final defaultValue) => defaultValue,
    SecretPluginSettingDefinition() => null,
    BooleanPluginSettingDefinition(:final defaultValue) => defaultValue,
    NumberPluginSettingDefinition(:final defaultValue) => defaultValue,
    SelectPluginSettingDefinition(:final defaultValue, :final options) =>
      defaultValue ?? options.first.value,
    MultiSelectPluginSettingDefinition(:final defaultValue) => defaultValue ?? <String>[],
  };

  String _kind(PluginSettingDefinition definition) => switch (definition) {
    TextPluginSettingDefinition() => 'text',
    SecretPluginSettingDefinition() => 'secret',
    BooleanPluginSettingDefinition() => 'boolean',
    NumberPluginSettingDefinition() => 'number',
    SelectPluginSettingDefinition() => 'select',
    MultiSelectPluginSettingDefinition() => 'multiSelect',
  };

  Future<PluginSettingsView> _view(_PluginSettingsDao settings, PluginManifest manifest) async {
    final state = await settings.read();
    final rows = state.rows;
    final stored = {for (final row in rows) row.id: row};
    final secrets = state.secrets;
    final values = <String, Object?>{};
    final migrated = <String>{};
    final currentIds = manifest.settings.map((s) => s.id).toSet();
    for (final row in rows) {
      if (!currentIds.contains(row.id)) migrated.add(row.id);
    }
    for (final secret in secrets) {
      if (!currentIds.contains(secret) ||
          manifest.settings.where((s) => s.id == secret).first is! SecretPluginSettingDefinition) {
        migrated.add(secret);
      }
    }
    for (final definition in manifest.settings) {
      final kind = _kind(definition);
      final row = stored[definition.id];
      if (kind == 'secret') {
        if (row != null) migrated.add(definition.id);
        continue;
      }
      if (secrets.contains(definition.id)) migrated.add(definition.id);
      Object? saved;
      if (row != null && row.kind == kind) {
        try {
          saved = jsonDecode(row.value);
        } on FormatException {
          /* Invalid old value migrates. */
        }
      }
      if (saved is List && definition is MultiSelectPluginSettingDefinition) {
        final selected = saved
            .where((item) => item is String && definition.options.any((o) => o.value == item))
            .cast<String>()
            .toList();
        // An explicitly empty selection remains valid; stale selections that
        // all disappeared use the new manifest's default instead.
        saved = selected.isEmpty && saved.isNotEmpty ? _default(definition) : selected;
      }
      final replacement = definition.acceptsValue(saved) ? saved : _default(definition);
      if (row != null &&
          (row.kind != kind || (replacement == null || jsonEncode(replacement) != row.value))) {
        migrated.add(definition.id);
      }
      if (replacement != null) {
        values[definition.id] = replacement is List
            ? List<String>.unmodifiable(replacement.cast<String>())
            : replacement;
      }
    }
    if (migrated.isNotEmpty) {
      await settings.replace(
        migrated.map((changed) {
          final definition = manifest.settings.where((s) => s.id == changed).firstOrNull;
          final value = values[changed];
          final ordinary =
              definition != null && value != null && definition is! SecretPluginSettingDefinition;
          return (
            id: changed,
            value: ordinary ? jsonEncode(value) : null,
            kind: ordinary ? _kind(definition) : null,
            sealed: null,
          );
        }),
        state.revision + 1,
      );
    }
    return PluginSettingsView(
      manifest.settings,
      values,
      secrets.difference(migrated),
      state.revision + (migrated.isEmpty ? 0 : 1),
      migrated,
    );
  }

  /// Reads host UI settings without executing a plugin entry or revealing secrets.
  Future<PluginSettingsView> readSettings(String installationId, PluginManifest manifest) =>
      _serial(
        installationId,
        () async => await _view((await _db(installationId)).settings, manifest),
      );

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
    Future<PluginSettingsView> apply() => _serial(installationId, () async {
      final db = await _db(installationId);
      final current = await _view(db.settings, manifest);
      if (current.revision != expectedRevision) throw const PluginSettingsConflict();
      final definitions = {for (final d in manifest.settings) d.id: d};
      final values = Map<String, Object?>.of(current.values);
      final secrets = Set<String>.of(current.secretsPresent);
      final replacements = <String, Uint8List>{};
      final newSecrets = <String>[];
      final changedIds = <String>{};
      for (final change in changes) {
        if (!changedIds.add(change.id)) throw const PluginSettingsInvalid();
        final definition = definitions[change.id];
        if (definition == null) throw const PluginSettingsInvalid();
        switch (change) {
          case SetPluginSetting(:final value):
            if (definition is SecretPluginSettingDefinition || !definition.acceptsValue(value)) {
              throw const PluginSettingsInvalid();
            }
            values[change.id] = value;
          case RemovePluginSetting():
            if (definition is SecretPluginSettingDefinition && secrets.contains(change.id)) {
              await _key(create: false);
            }
            values.remove(change.id);
            secrets.remove(change.id);
          case ReplacePluginSecret(:final value):
            if (definition is! SecretPluginSettingDefinition) throw const PluginSettingsInvalid();
            replacements[change.id] = await _seal(installationId, change.id, value);
            newSecrets.add(value);
            secrets.add(change.id);
        }
      }
      for (final definition in manifest.settings) {
        if (definition.required &&
            (definition is SecretPluginSettingDefinition
                ? !secrets.contains(definition.id)
                : !values.containsKey(definition.id) && _default(definition) == null)) {
          throw const PluginSettingsInvalid();
        }
      }
      await db.settings.replace(
        changes.map(
          (change) => (
            id: change.id,
            value: change is SetPluginSetting ? jsonEncode(change.value) : null,
            kind: change is SetPluginSetting ? _kind(definitions[change.id]!) : null,
            sealed: replacements[change.id],
          ),
        ),
        current.revision + 1,
      );
      _logs.retainSecrets(installationId, newSecrets);
      return await _view(db.settings, manifest);
    });
    return changes.any(
          (change) =>
              change is ReplacePluginSecret ||
              change is RemovePluginSetting &&
                  manifest.settings.any(
                    (d) => d.id == change.id && d is SecretPluginSettingDefinition,
                  ),
        )
        ? _serial('recovery', apply)
        : apply();
  }

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) => _serial('recovery', () async {
    final binding = _bindings[artifact.pluginId];
    if (binding == null ||
        !identical(binding.artifact, artifact) ||
        binding.manifest.version.value != artifact.pluginVersion ||
        binding.manifest.pluginApiVersion.value != artifact.pluginApiVersion) {
      return null;
    }
    return await _serial(binding.id, () async {
      final view = await _view((await _db(binding.id)).settings, binding.manifest);
      final values = Map<String, Object?>.of(view.values);
      final secrets = <String>[];
      for (final definition in binding.manifest.settings) {
        if (definition is! SecretPluginSettingDefinition) continue;
        if (view.secretsPresent.contains(definition.id)) {
          final db = await _db(binding.id);
          final sealed = await db.settings.readSecret(definition.id);
          final plaintext = await _unseal(binding.id, definition.id, sealed);
          values[definition.id] = plaintext;
          secrets.add(plaintext);
        }
        if (definition.required && !values.containsKey(definition.id)) return null;
      }
      for (final definition in binding.manifest.settings) {
        if (definition.required && !values.containsKey(definition.id)) return null;
      }
      final types = Map<String, Object?>.unmodifiable({
        for (final d in binding.manifest.settings) d.id: _kind(d),
      });
      final snapshot = Map<String, Object?>.unmodifiable({
        'settings': Map<String, Object?>.unmodifiable({
          'revision': view.revision,
          'types': types,
          'values': Map<String, Object?>.unmodifiable(values),
        }),
        'platform': binding.platform,
        'locale': currentLocale().value,
      });
      _logs.retainSecrets(binding.id, secrets);
      return _Session(this, binding.id, artifact.pluginId, artifact.pluginVersion, snapshot);
    });
  });

  /// Reads one installation's storage without accepting a plugin-provided identity.
  Future<Object?> storage(
    String id,
    PluginStorageCommand command,
    PluginCancellationToken? cancellation,
  ) async {
    // Validation precedes installation locking and database opening, as does
    // rejection of malformed protocol payloads.
    final validated = _PluginStorageDao.validate(command);
    if (validated.error case final String code) return {'code': code};
    final operation = command.operation;
    final ops = validated.operations;
    if (operation == PluginHostOperation.storageGet ||
        operation == PluginHostOperation.storageHas) {
      return await _serial(id, () async {
        final dao = (await _db(id)).storage;
        final key = (ops.single! as Map<Object?, Object?>)['key']! as String;
        return await dao.read(key, has: operation == PluginHostOperation.storageHas);
      });
    }
    return await _serial(id, () async {
      if (cancellation?.isCancelled ?? false) return {'code': 'capability.denied'};
      final dao = (await _db(id)).storage;
      return await dao.write(
        ops,
        cancellation,
        removing: operation == PluginHostOperation.storageRemove,
      );
    });
  }

  /// A read-only, redacted host log API for a future UI.
  PluginLogView readLogs(String installationId, {String? level}) =>
      _logs.read(installationId, level: level);

  /// Clears plugin diagnostics and the dropped-entry count.
  void clearLogs(String installationId) => _logs.clear(installationId);

  /// Closes every active database and releases all in-memory diagnostics.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _idle.values) {
      timer.cancel();
    }
    _idle.clear();
    await Future.wait(_writeLocks.values);
    await Future.wait(_closing.values);
    for (final handle in _open.values) {
      await (await handle).db.close();
    }
    _open.clear();
    _logs.dispose();
  }
}

final class _Binding {
  const _Binding(this.id, this.manifest, this.platform, this.artifact);

  final String id;
  final PluginManifest manifest;
  final String platform;
  final PluginExecutableArtifact artifact;
}

final class _Session implements PluginHostSession {
  const _Session(this.host, this.id, this.pluginId, this.version, this.snapshot);

  final PluginHostPersistence host;
  final String id;
  final String pluginId;
  final String version;
  @override
  final Map<String, Object?> snapshot;

  @override
  Future<Object?> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) => host.storage(id, command, cancellationToken);

  @override
  bool log(String level, String message, Object? details, String invocationId, int callId) =>
      host._logs.add(id, pluginId, version, invocationId, level, message, details, callId: callId);

  @override
  void dropLogs(int count) => host._logs.drop(id, count);

  @override
  void capture(String code, String invocationId, [int? callId]) =>
      host._logs.add(id, pluginId, version, invocationId, 'error', code, null, callId: callId);
}
