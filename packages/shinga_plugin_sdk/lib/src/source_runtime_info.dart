import 'package:plugin_protocol/plugin_values.dart';

/// An immutable description of the selected execution profile.
final class SourceRuntimeInfo {
  /// Creates the worker-local runtime information.
  SourceRuntimeInfo(this.platform, this.locale, Set<String> capabilities)
    : capabilities = Set.unmodifiable(capabilities);

  /// The execution platform.
  final String platform;

  /// The effective application locale at worker launch.
  final LocaleTag locale;

  /// Profile-supported capabilities, not operation grants.
  final Set<String> capabilities;
}
