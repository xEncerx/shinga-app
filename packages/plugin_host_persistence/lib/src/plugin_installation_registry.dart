import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:plugin_host_persistence/src/plugin_installation_store.dart';

/// Durable host metadata; source bytes are stored separately as exact snapshots.
final class PluginRegistryEntry {
  /// Captures one admitted installation without runtime authority.
  PluginRegistryEntry({
    required this.pluginId,
    required this.installationId,
    required this.snapshotId,
    required this.digest,
    required this.enabled,
    required this.origin,
    required this.signerKey,
    required this.projectId,
    required List<String> grantedHosts,
  }) : grantedHosts = List.unmodifiable(grantedHosts) {
    PluginInstallationStore.validateIdentity(installationId);
    PluginInstallationStore.validateIdentity(snapshotId);
    if (projectId != null) PluginInstallationStore.validateIdentity(projectId!);
    if (!const {'imported', 'localProject'}.contains(origin) ||
        (origin == 'localProject') != (projectId != null) ||
        (origin == 'imported') != (signerKey != null)) {
      throw ArgumentError('Invalid installation origin');
    }
  }

  factory PluginRegistryEntry._parse(Map<String, dynamic> value) {
    final entry = PluginRegistryEntry(
      pluginId: value['pluginId'] as String,
      installationId: value['installationId'] as String,
      snapshotId: value['snapshotId'] as String,
      digest: value['digest'] as String,
      enabled: value['enabled'] as bool,
      origin: value['origin'] as String,
      signerKey: value['signerKey'] as String?,
      projectId: value['projectId'] as String?,
      grantedHosts: (value['grantedHosts'] as List).cast<String>(),
    );
    PluginInstallationStore.validateIdentity(entry.installationId);
    PluginInstallationStore.validateIdentity(entry.snapshotId);
    return entry;
  }

  /// Manifest identity, not an execution identity.
  final String pluginId;

  /// Opaque installation identity preserved only by authenticated continuity.
  final String installationId;

  /// Exact snapshot identity owned by this registry.
  final String snapshotId;

  /// Digest of the selected exact package content.
  final String digest;

  /// Whether execution was explicitly enabled.
  final bool enabled;

  /// Acquisition kind retained for display and continuity decisions.
  final String origin;

  /// Authenticated public key, absent for genuine local drafts.
  final String? signerKey;

  /// Host-owned workspace provenance, absent for imported packages.
  final String? projectId;

  /// Explicit approved host patterns, never inferred from the manifest.
  final List<String> grantedHosts;

  Map<String, Object?> _json() => {
    'pluginId': pluginId,
    'installationId': installationId,
    'snapshotId': snapshotId,
    'digest': digest,
    'enabled': enabled,
    'origin': origin,
    'signerKey': signerKey,
    'projectId': projectId,
    'grantedHosts': grantedHosts,
  };
}

/// Owns atomic activation, crash-completable deletion and snapshot reclamation.
///
/// A new snapshot is flushed before the registry commit. The registry is the
/// sole commit point; interruption leaves either the previous or next release.
/// Retired databases remain tombstoned until physical deletion succeeds.
final class PluginInstallationRegistry {
  /// Uses package-owned storage and database retirement, never AppDatabase.
  PluginInstallationRegistry(this.directory, this._store);

  /// Package-owned registry directory.
  final Directory directory;
  final PluginInstallationStore _store;
  final Map<String, PluginRegistryEntry> _entries = {};
  final Set<String> _retired = {};
  Future<void> _tail = Future<void>.value();
  bool _closed = false;
  bool _opened = false;

  File get _registry => File(path.join(directory.path, 'registry.json'));
  Directory get _snapshots => Directory(path.join(directory.path, 'snapshots'));

  Future<T> _serial<T>(Future<T> Function() action) {
    if (_closed) return Future.error(StateError('Registry is closed'));
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Recovers committed retirements and discards uncommitted snapshots.
  Future<void> open() => _serial(() async {
    if (_opened) return;
    await _snapshots.create(recursive: true);
    final entries = <String, PluginRegistryEntry>{};
    final retired = <String>{};
    if (_registry.existsSync()) {
      final value = jsonDecode(await _registry.readAsString()) as Map<String, dynamic>;
      if (value['schema'] != 1) throw StateError('Unsupported installation registry');
      for (final json in value['entries'] as List) {
        final entry = PluginRegistryEntry._parse(json as Map<String, dynamic>);
        if (entries.containsKey(entry.pluginId)) throw StateError('Invalid installation registry');
        entries[entry.pluginId] = entry;
      }
      for (final id in (value['retired'] as List).cast<String>()) {
        PluginInstallationStore.validateIdentity(id);
        retired.add(id);
      }
    }
    _entries
      ..clear()
      ..addAll(entries);
    _retired
      ..clear()
      ..addAll(retired);
    await _recover();
    _opened = true;
  });

  /// Current immutable metadata without executing any providers.
  List<PluginRegistryEntry> get entries => List.unmodifiable(_entries.values);

  /// Reads only a registry-selected snapshot, never a caller-supplied path.
  Future<Map<String, List<int>>> readSnapshot(PluginRegistryEntry entry) => _serial(() async {
    if (!identical(_entries[entry.pluginId], entry)) throw StateError('Stale registry entry');
    final file = File(path.join(_snapshots.path, '${entry.snapshotId}.json'));
    if (await file.length() > 8 * 1024 * 1024) throw StateError('Invalid installation snapshot');
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return {for (final item in json.entries) item.key: base64Decode(item.value as String)};
  });

  /// Commits selected bytes before retiring any replaced installation database.
  Future<void> activate(PluginRegistryEntry entry, Map<String, List<int>> selectedFiles) {
    final captured = {
      for (final file in selectedFiles.entries) file.key: Uint8List.fromList(file.value),
    };
    return _serial(() async {
      _requireOpen();
      await _recover();
      final file = File(path.join(_snapshots.path, '${entry.snapshotId}.json'));
      if (!file.existsSync()) {
        await _atomic(
          file,
          jsonEncode({for (final item in captured.entries) item.key: base64Encode(item.value)}),
        );
      }
      final old = _entries[entry.pluginId];
      final nextRetired = Set<String>.of(_retired);
      if (old != null && old.installationId != entry.installationId) {
        nextRetired.add(old.installationId);
      }
      final next = Map<String, PluginRegistryEntry>.of(_entries)..[entry.pluginId] = entry;
      await _commit(next, nextRetired);
      await _recover();
    });
  }

  /// Atomically revokes registry authority before physically deleting old state.
  Future<void> remove(String pluginId, String expectedInstallationId) => _serial(() async {
    _requireOpen();
    final old = _entries[pluginId];
    if (old?.installationId != expectedInstallationId) throw StateError('Stale installation');
    await _commit(Map.of(_entries)..remove(pluginId), {..._retired, expectedInstallationId});
    await _recover();
  });

  void _requireOpen() {
    if (!_opened) throw StateError('Registry is not open');
  }

  Future<void> _commit(Map<String, PluginRegistryEntry> entries, Set<String> retired) async {
    await _atomic(
      _registry,
      jsonEncode({
        'schema': 1,
        'entries': entries.values.map((entry) => entry._json()).toList(),
        'retired': retired.toList()..sort(),
      }),
    );
    _entries
      ..clear()
      ..addAll(entries);
    _retired
      ..clear()
      ..addAll(retired);
  }

  Future<void> _recover() async {
    for (final id in _retired.toList()) {
      await _store.retire(id);
      await _commit(Map.of(_entries), Set.of(_retired)..remove(id));
    }
    final keep = _entries.values.map((entry) => '${entry.snapshotId}.json').toSet();
    await for (final entity in _snapshots.list()) {
      if (entity is File && !keep.contains(path.basename(entity.path))) await entity.delete();
    }
  }

  Future<void> _atomic(File destination, String contents) async {
    final temporary = File('${destination.path}.pending');
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(destination.path);
  }

  /// Drains registry commits; database ownership remains with persistence.
  Future<void> dispose() async {
    _closed = true;
    await _tail;
  }
}
