import 'dart:convert';

import 'package:plugin_host_persistence/plugin_host_persistence.dart';

/// Human-readable clipboard format over the host's redacted projection only.
extension PluginLogText on PluginLogEntry {
  /// Indented structured data, independent of row expansion.
  String? get formattedDetails =>
      details == null ? null : const JsonEncoder.withIndent('  ').convert(details);

  /// Includes the complete diagnostic even while its details are collapsed.
  String get copyText {
    final header = '${time.toLocal().toIso8601String()} [$level] $message';
    final json = formattedDetails;
    return json == null ? header : '$header\n$json';
  }
}
