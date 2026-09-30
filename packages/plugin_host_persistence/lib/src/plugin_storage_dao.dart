part of 'package:plugin_host_persistence/src/plugin_host_persistence.dart';

/// Owns storage limits, queries and cancellation-aware atomic writes.
final class _PluginStorageDao {
  const _PluginStorageDao(this._db);

  final PluginDatabase _db;

  static ({List<Object?> operations, String? error}) validate(PluginStorageCommand command) {
    if (!command.hasValidShape) {
      throw const PluginProtocolException('host_call.payload_invalid');
    }
    final operation = command.operation;
    final payload = command.payload! as Map<Object?, Object?>;
    if (operation == PluginHostOperation.storageBatch && payload['operations'] is! List<Object?>) {
      return (operations: const [], error: 'storage.invalid_value');
    }
    final ops = operation == PluginHostOperation.storageBatch
        ? payload['operations']! as List<Object?>
        : <Object?>[
            {
              'method': switch (operation) {
                PluginHostOperation.storageGet => 'get',
                PluginHostOperation.storageSet => 'set',
                PluginHostOperation.storageRemove => 'remove',
                PluginHostOperation.storageHas => 'has',
                _ => throw const PluginProtocolException('host_call.payload_invalid'),
              },
              ...payload.cast<String, Object?>(),
            },
          ];
    if (ops.length > 64) return (operations: const [], error: 'storage.invalid_value');
    for (final op in ops) {
      final item = op! as Map<Object?, Object?>;
      if (item['key'] is! String ||
          (item['key']! as String).isEmpty ||
          utf8.encode(item['key']! as String).length > 128) {
        return (operations: const [], error: 'storage.invalid_key');
      }
      if (item['method'] == 'set') {
        if (!item.containsKey('value') || item['value'] == null) {
          return (operations: const [], error: 'storage.invalid_value');
        }
        try {
          const BoundedJsonCodec(
            maxBytes: 32 * 1024,
            hardMaxBytes: PluginProtocolLimits.maxInputBytes,
          ).measure(item['value']);
        } on PluginProtocolException {
          return (operations: const [], error: 'storage.invalid_value');
        }
      }
    }
    return (operations: ops, error: null);
  }

  Future<Object?> read(String key, {required bool has}) async {
    final rows = await (_db.select(
      _db.pluginStorageEntries,
    )..where((table) => table.key.equals(key))).get();
    return {
      'value': has
          ? rows.isNotEmpty
          : rows.isEmpty
          ? null
          : jsonDecode(rows.single.value),
    };
  }

  Future<Object?> write(
    List<Object?> ops,
    PluginCancellationToken? cancellation, {
    required bool removing,
  }) async {
    try {
      Object? result;
      await _db.transaction(() async {
        if (cancellation?.isCancelled ?? false) throw const _WriteCancelled();
        final rows = await _db.select(_db.pluginStorageEntries).get();
        final finalValues = {for (final row in rows) row.key: row.value};
        for (final item in ops) {
          final op = item! as Map<Object?, Object?>;
          final key = op['key']! as String;
          if (op['method'] == 'remove') {
            result = finalValues.remove(key) != null;
          } else {
            finalValues[key] = jsonEncode(op['value']);
          }
        }
        final bytes = finalValues.entries.fold<int>(
          0,
          (sum, e) => sum + utf8.encode(e.key).length + utf8.encode(e.value).length,
        );
        if (finalValues.length > 1024 || bytes > 1024 * 1024) {
          throw const _QuotaExceeded();
        }
        if (cancellation?.isCancelled ?? false) throw const _WriteCancelled();
        for (final item in ops) {
          final op = item! as Map<Object?, Object?>;
          final key = op['key']! as String;
          if (op['method'] == 'remove') {
            await (_db.delete(
              _db.pluginStorageEntries,
            )..where((table) => table.key.equals(key))).go();
          } else {
            await _db
                .into(_db.pluginStorageEntries)
                .insertOnConflictUpdate(
                  PluginStorageEntriesCompanion.insert(key: key, value: jsonEncode(op['value'])),
                );
          }
        }
        if (cancellation?.isCancelled ?? false) throw const _WriteCancelled();
        // Commit starts only after the last cancellation check; Drift transaction
        // completion is awaited even if the invocation is cancelled meanwhile.
      });
      return {'value': removing ? result : null};
    } on _QuotaExceeded {
      return {'code': 'storage.quota_exceeded'};
    } on _WriteCancelled {
      return {'code': 'capability.denied'};
    } on Object {
      return {'code': 'storage.commit_failed'};
    }
  }
}

final class _QuotaExceeded implements Exception {
  const _QuotaExceeded();
}

final class _WriteCancelled implements Exception {
  const _WriteCancelled();
}
