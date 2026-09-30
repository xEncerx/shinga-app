part of 'package:plugin_host_persistence/src/plugin_host_persistence.dart';

/// Owns settings, ciphertext and revision queries for one installation handle.
final class _PluginSettingsDao {
  const _PluginSettingsDao(this._db);

  final PluginDatabase _db;

  Future<void> ensureReady() async {
    await _db.customSelect('SELECT revision FROM plugin_revisions WHERE id = 1').getSingle();
  }

  Future<({List<PluginSetting> rows, Set<String> secrets, int revision})> read() async {
    final rows = await _db.select(_db.pluginSettings).get();
    final secrets = (await _db.select(_db.pluginSecrets).get()).map((row) => row.id).toSet();
    final revision = (await _db.select(_db.pluginRevisions).getSingle()).revision;
    return (rows: rows, secrets: secrets, revision: revision);
  }

  Future<Uint8List> readSecret(String id) async {
    final row = await (_db.select(
      _db.pluginSecrets,
    )..where((table) => table.id.equals(id))).getSingle();
    return row.sealed;
  }

  Future<void> deleteSecrets() async {
    await _db.delete(_db.pluginSecrets).go();
  }

  /// Both migration and patch replace their affected rows and revision atomically.
  Future<void> replace(
    Iterable<({String id, String? value, String? kind, Uint8List? sealed})> changes,
    int revision,
  ) => _db.transaction(() async {
    for (final change in changes) {
      await (_db.delete(_db.pluginSettings)..where((table) => table.id.equals(change.id))).go();
      await (_db.delete(_db.pluginSecrets)..where((table) => table.id.equals(change.id))).go();
      if (change.value case final String value) {
        await _db
            .into(_db.pluginSettings)
            .insert(
              PluginSettingsCompanion.insert(id: change.id, value: value, kind: change.kind!),
            );
      } else if (change.sealed case final Uint8List sealed) {
        await _db
            .into(_db.pluginSecrets)
            .insert(
              PluginSecretsCompanion.insert(id: change.id, sealed: sealed),
            );
      }
    }
    await (_db.update(_db.pluginRevisions)..where((table) => table.id.equals(1))).write(
      PluginRevisionsCompanion(revision: Value(revision)),
    );
  });
}
