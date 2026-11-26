import 'package:d4rt/d4rt.dart';

part 'source_settings_exception.g.dart';
part 'source_settings_exception.native_graph.g.dart';

/// A settings failure with a stable, non-sensitive [code].
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceSettingsException implements Exception {
  /// Creates an operation failure.
  const SourceSettingsException(this.code);

  /// One of `settings.unknown_id` and `settings.invalid_type`.
  final String code;
}
