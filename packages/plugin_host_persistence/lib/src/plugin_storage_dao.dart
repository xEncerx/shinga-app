import 'dart:convert';
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_protocol/plugin_storage.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

/// Owns namespace queries, final-state quotas, and cancellation-aware commits.
final class PluginStorageDao {
  /// Uses the database belonging to the admitted installation lifetime.
  const PluginStorageDao(this._db);

  final PluginDatabase _db;

  /// Reads actual API data without constructing native control envelopes.
  Future<PluginStorageOutcome> read(PluginStorageRead command) async {
    final rows = await (_db.select(
      _db.pluginStorageEntries,
    )..where((table) => table.key.equals(command.key))).get();
    return PluginStorageSuccess(
      command.operation == PluginHostOperation.storageHas
          ? rows.isNotEmpty
          : rows.isEmpty
          ? null
          : jsonDecode(rows.single.value),
    );
  }

  /// Applies the prepared order atomically, reusing each put's one encoding.
  ///
  /// Quotas apply to the final namespace, not transient batch states. The last
  /// cancellation checkpoint is inside the transaction before Drift starts
  /// commit; after that checkpoint the commit outcome is awaited unconditionally.
  Future<PluginStorageOutcome> write(
    PluginStorageWrite command,
    PluginCancellationToken? cancellation,
  ) async {
    try {
      var removed = false;
      await _db.transaction(() async {
        _checkCancellation(cancellation);
        final rows = await _db.select(_db.pluginStorageEntries).get();
        final finalValues = <String, ({int keyBytes, int valueBytes})>{
          for (final row in rows)
            row.key: (
              keyBytes: PluginHostBridgeProtocol.utf8Bytes(row.key),
              valueBytes: PluginHostBridgeProtocol.utf8Bytes(row.value),
            ),
        };
        for (final mutation in command.mutations) {
          switch (mutation) {
            case PluginStorageDelete():
              removed = finalValues.remove(mutation.key) != null;
            case PluginStoragePut():
              finalValues[mutation.key] = (
                keyBytes: mutation.keyBytes,
                valueBytes: mutation.valueBytes,
              );
          }
        }
        var bytes = 0;
        for (final value in finalValues.values) {
          bytes += value.keyBytes + value.valueBytes;
        }
        if (finalValues.length > PluginStorageLimits.maxNamespaceKeys ||
            bytes > PluginStorageLimits.maxNamespaceBytes) {
          throw const _QuotaExceeded();
        }
        _checkCancellation(cancellation);
        for (final mutation in command.mutations) {
          switch (mutation) {
            case PluginStorageDelete():
              await (_db.delete(
                _db.pluginStorageEntries,
              )..where((table) => table.key.equals(mutation.key))).go();
            case PluginStoragePut():
              await _db
                  .into(_db.pluginStorageEntries)
                  .insertOnConflictUpdate(
                    PluginStorageEntriesCompanion.insert(
                      key: mutation.key,
                      value: mutation.encodedValue,
                    ),
                  );
          }
        }
        _checkCancellation(cancellation);
        // Passing this checkpoint starts commit. Its physical completion remains
        // awaited even when invocation delivery is detached during the commit.
      });
      return PluginStorageSuccess(
        command.operation == PluginHostOperation.storageRemove ? removed : null,
      );
    } on _QuotaExceeded {
      return const PluginStorageFailure(PluginStorageFailureCode.quotaExceeded);
    } on _WriteCancelled {
      return const PluginStorageFailure(PluginStorageFailureCode.capabilityDenied);
    } on Object {
      return const PluginStorageFailure(PluginStorageFailureCode.commitFailed);
    }
  }
}

void _checkCancellation(PluginCancellationToken? cancellation) {
  if (cancellation?.isCancelled ?? false) throw const _WriteCancelled();
}

final class _QuotaExceeded implements Exception {
  const _QuotaExceeded();
}

final class _WriteCancelled implements Exception {
  const _WriteCancelled();
}
