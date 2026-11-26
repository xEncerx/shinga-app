import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/storage_operation.dart';

part 'source_storage.g.dart';
part 'source_storage.native_graph.g.dart';

/// Accesses host-owned, installation-scoped plugin storage.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
abstract interface class SourceStorage {
  /// Reads a key, returning null when absent.
  Future<JsonValue> get(String key);

  /// Atomically replaces one key.
  Future<void> set(String key, Object value);

  /// Removes a key, returning whether it existed.
  Future<bool> remove(String key);

  /// Reports whether a key exists.
  Future<bool> has(String key);

  /// Commits ordered operations together or commits none.
  Future<void> batch(List<StorageOperation> operations);
}
