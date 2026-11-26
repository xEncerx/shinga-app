import 'package:d4rt/d4rt.dart';

part 'source_storage_exception.g.dart';
part 'source_storage_exception.native_graph.g.dart';

/// A storage failure with a stable, non-sensitive [code].
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceStorageException implements Exception {
  /// Creates an operation failure.
  const SourceStorageException(this.code);

  /// The safe storage or capability denial code.
  final String code;
}
