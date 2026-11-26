import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_values.dart';

part 'source_logger.g.dart';
part 'source_logger.native_graph.g.dart';

/// Sends bounded best-effort diagnostic entries to the host.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
abstract interface class SourceLogger {
  /// Emits a debug entry.
  void debug(String message, [Map<String, JsonValue>? details]);

  /// Emits an informational entry.
  void info(String message, [Map<String, JsonValue>? details]);

  /// Emits a warning entry.
  void warn(String message, [Map<String, JsonValue>? details]);

  /// Emits an error entry.
  void error(String message, [Map<String, JsonValue>? details]);
}

/// Checks the shared outer shape before bridge resource admission.
bool nativeLoggerAcceptsOuterShape(Object? message, Object? details) =>
    message is String && (details == null || details is Map);
