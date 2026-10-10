import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/api/plugin_api_adapter.dart';

/// Immutable exact-version registry of trusted Plugin API adapters.
final class PluginApiRegistry {
  /// Creates a registry and validates exact API and method selections.
  PluginApiRegistry({
    required Iterable<PluginApiAdapter> adapters,
  }) {
    final byVersion = <int, PluginApiAdapter>{};
    for (final adapter in adapters) {
      final apiVersion = adapter.pluginApiVersion;
      if (!_validVersion(apiVersion)) {
        throw ArgumentError.value(
          apiVersion,
          'adapter.pluginApiVersion',
          'must be a positive JS-safe integer',
        );
      }
      final methods = adapter.methodNames.toSet();
      if (methods.length != adapter.methodNames.length ||
          adapter.requiredMethodNames.intersection(adapter.optionalMethodNames).isNotEmpty ||
          !methods.containsAll(adapter.requiredMethodNames) ||
          !methods.containsAll(adapter.optionalMethodNames) ||
          methods.length !=
              adapter.requiredMethodNames.length + adapter.optionalMethodNames.length) {
        throw ArgumentError.value(
          adapter.methodNames,
          'adapter.methodNames',
          'must be the disjoint union of required and optional methods',
        );
      }
      if (byVersion.containsKey(apiVersion)) {
        throw ArgumentError.value(
          apiVersion,
          'adapters',
          'contains a duplicate Plugin API version',
        );
      }
      byVersion[apiVersion] = adapter;
    }
    _byVersion = Map<int, PluginApiAdapter>.unmodifiable(byVersion);
    supportedVersions = Set.unmodifiable(_byVersion.keys);
  }

  late final Map<int, PluginApiAdapter> _byVersion;

  /// The exact Plugin API versions derived solely from registered adapters.
  late final Set<int> supportedVersions;

  /// Returns the adapter for exact [version], or `null` when unavailable.
  PluginApiAdapter? adapterForVersion(int version) => _byVersion[version];
}

bool _validVersion(int value) {
  return value > 0 && value <= PluginProtocolLimits.maxJsSafeInteger;
}
