import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:plugin_host_persistence/src/device_secret_vault.dart';
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_host_persistence/src/plugin_host_work_cancelled.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart'
    show PluginCancellationToken, PluginSettingSnapshot;

/// One coherent row replacement in an atomic settings transaction.
sealed class PluginSettingsWrite {
  /// Captures the affected setting identity.
  const PluginSettingsWrite(this.id);

  /// The affected setting.
  final String id;
}

/// A semantically validated ordinary value, encoded once during planning.
final class PluginOrdinarySettingWrite extends PluginSettingsWrite {
  PluginOrdinarySettingWrite._(super.id, this.setting, this.kind);

  /// The sole owned semantic value, reusable by a coherent invocation snapshot.
  final PluginSettingSnapshot setting;

  /// The owned effective value used by planning and read-only views.
  Object get value => setting.value!;

  /// The existing database category.
  final String kind;

  /// The planned JSON text, computed once only when comparison or writing needs it.
  late final String encodedValue = jsonEncode(value);

  /// Returns a validated owned candidate or the existing fallback signal.
  static PluginOrdinarySettingWrite? tryCreate(
    PluginSettingDefinition definition,
    Object? value,
  ) {
    if (value == null || definition.kind == PluginSettingKind.secret) return null;
    final setting = PluginSettingSnapshot.tryCreate(definition, value);
    if (setting == null) return null;
    return PluginOrdinarySettingWrite._(
      definition.id,
      setting,
      PluginSettingsDao.storageKind(definition.kind),
    );
  }
}

/// A ciphertext replacement without an ordinary value representation.
final class PluginSecretSettingWrite extends PluginSettingsWrite {
  /// Retains ciphertext produced by the admitted device vault.
  const PluginSecretSettingWrite(super.id, this.sealed);

  /// The authenticated ciphertext.
  final DeviceCiphertext sealed;
}

/// Removes either previously retained representation.
final class PluginDeleteSettingWrite extends PluginSettingsWrite {
  /// Plans an unset or obsolete declaration.
  const PluginDeleteSettingWrite(super.id);
}

/// Owns settings, ciphertext and revision queries for one installation handle.
final class PluginSettingsDao {
  /// Binds all queries to one installation database.
  const PluginSettingsDao(this._db);

  final PluginDatabase _db;

  /// The existing persisted spelling, independent of manifest type identifiers.
  static String storageKind(PluginSettingKind kind) =>
      kind == PluginSettingKind.number ? 'number' : kind.id;

  /// Awaits schema initialization and the existing installation revision row.
  Future<void> ensureReady() async {
    // Opening succeeds only after the existing schema has initialized.
    await _db.customSelect('SELECT revision FROM plugin_revisions WHERE id = 1').getSingle();
  }

  /// Reads rows, ciphertext identities and revision in the owner's serial scope.
  ///
  /// The installation owner must exclude other settings writes for this entire
  /// read; the individual queries alone do not establish a coherent snapshot.
  Future<({List<PluginSetting> rows, Set<String> secrets, int revision})> read() async {
    final rows = await _db.select(_db.pluginSettings).get();
    final secrets = (await _db.select(_db.pluginSecrets).get()).map((row) => row.id).toSet();
    final revision = (await _db.select(_db.pluginRevisions).getSingle()).revision;
    return (rows: rows, secrets: secrets, revision: revision);
  }

  /// Reads admitted ciphertext without acquiring the device key.
  Future<Uint8List> readSecret(String id) async {
    final row = await (_db.select(
      _db.pluginSecrets,
    )..where((table) => table.id.equals(id))).getSingle();
    return row.sealed;
  }

  /// Invalidates all installation secrets before recovery rotates the key.
  Future<void> deleteSecrets() async {
    await _db.delete(_db.pluginSecrets).go();
  }

  /// Both migration and patch replace their affected rows and revision atomically.
  ///
  /// The caller owns installation serialization and any required vault admission,
  /// including deletion of retained ciphertext. This DAO does not acquire locks
  /// or read keys; secret replacements can only carry vault-minted ciphertext.
  Future<void> replace(
    Iterable<PluginSettingsWrite> changes,
    int revision, {
    PluginCancellationToken? cancellationToken,
  }) => _db.transaction(() async {
    _checkCancellation(cancellationToken);
    for (final change in changes) {
      _checkCancellation(cancellationToken);
      await (_db.delete(_db.pluginSettings)..where((table) => table.id.equals(change.id))).go();
      await (_db.delete(_db.pluginSecrets)..where((table) => table.id.equals(change.id))).go();
      switch (change) {
        case PluginOrdinarySettingWrite(:final encodedValue, :final kind):
          await _db
              .into(_db.pluginSettings)
              .insert(
                PluginSettingsCompanion.insert(id: change.id, value: encodedValue, kind: kind),
              );
        case PluginSecretSettingWrite(:final sealed):
          await _db
              .into(_db.pluginSecrets)
              .insert(PluginSecretsCompanion.insert(id: change.id, sealed: sealed.bytes));
        case PluginDeleteSettingWrite():
          break;
      }
    }
    await (_db.update(_db.pluginRevisions)..where((table) => table.id.equals(1))).write(
      PluginRevisionsCompanion(revision: Value(revision)),
    );
    _checkCancellation(cancellationToken);
  });
}

void _checkCancellation(PluginCancellationToken? token) {
  if (token?.isCancelled ?? false) throw const PluginHostWorkCancelled();
}
