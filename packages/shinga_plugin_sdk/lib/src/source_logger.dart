import 'package:plugin_protocol/plugin_values.dart';

/// Sends bounded best-effort diagnostic entries to the host.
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
