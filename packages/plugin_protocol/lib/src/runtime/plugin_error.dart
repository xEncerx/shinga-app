import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/runtime/internal/protocol_validation.dart';

/// Stable public categories for plugin invocation failures.
enum PluginErrorCategory {
  /// The plugin method failed.
  pluginException('pluginException'),

  /// A value or message violated the external protocol contract.
  protocolViolation('protocolViolation'),

  /// The host rejected a requested operation.
  hostDenied('hostDenied'),

  /// The invocation exceeded an execution time limit.
  timeout('timeout'),

  /// The invocation exhausted an execution resource limit.
  executionLimit('executionLimit'),

  /// The caller cancelled the invocation.
  cancelled('cancelled'),

  /// The runtime adapter failed outside plugin-controlled behavior.
  engineFailure('engineFailure');

  const PluginErrorCategory(this.id);

  /// The frozen externally visible category ID, independent of Dart names.
  final String id;

  /// Resolves one category without aliases or unknown-value fallback.
  static PluginErrorCategory? fromId(String id) {
    for (final category in values) {
      if (category.id == id) return category;
    }
    return null;
  }
}

/// A safe stable error that can cross the plugin boundary.
@immutable
final class PluginError {
  /// Creates an error without retaining an internal exception or stack trace.
  factory PluginError({required PluginErrorCategory category, required String code}) {
    validateIdentifier(code, 'error.code.invalid');
    return PluginError._(category: category, code: code);
  }

  const PluginError._({required this.category, required this.code});

  /// The stable failure category.
  final PluginErrorCategory category;

  /// A stable machine-readable reason within [category].
  final String code;

  @override
  bool operator ==(Object other) {
    return other is PluginError && other.category == category && other.code == code;
  }

  @override
  int get hashCode => Object.hash(category, code);
}
