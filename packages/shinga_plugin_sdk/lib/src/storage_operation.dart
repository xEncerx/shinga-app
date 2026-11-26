import 'package:d4rt/d4rt.dart';

part 'storage_operation.g.dart';
part 'storage_operation.native_graph.g.dart';

/// One ordered mutation in an atomic plugin storage batch.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
sealed class StorageOperation {
  /// Creates an operation.
  const StorageOperation();

  /// Replaces one JSON value.
  const factory StorageOperation.set(String key, Object value) = SetStorageOperation;

  /// Removes one key.
  const factory StorageOperation.remove(String key) = RemoveStorageOperation;
}

/// Replaces one plugin storage value.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SetStorageOperation extends StorageOperation {
  /// Creates a set operation.
  const SetStorageOperation(this.key, this.value);

  /// The key to replace.
  final String key;

  /// A non-null JSON value.
  final Object value;
}

/// Removes one plugin storage value.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class RemoveStorageOperation extends StorageOperation {
  /// Creates a remove operation.
  const RemoveStorageOperation(this.key);

  /// The key to remove.
  final String key;
}
