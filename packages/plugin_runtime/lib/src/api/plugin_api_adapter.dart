import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';

/// Selects one exact public Plugin API and its internal transport.
abstract interface class PluginApiAdapter {
  /// The exact positive Plugin API version implemented by this adapter.
  int get pluginApiVersion;

  /// The exact internal wire protocol selected for this Plugin API.
  int get wireProtocolVersion;

  /// Validates method parameters and returns canonical boundary JSON.
  Object? validateMethodParams(String method, Object? params);

  /// Validates a successful method result and returns canonical boundary JSON.
  Object? validateMethodResult(String method, Object? result);
}

/// The built-in prerelease Plugin API-v1 contract.
final class PluginApiV1Adapter implements PluginApiAdapter {
  /// Creates the immutable API-v1 adapter.
  const PluginApiV1Adapter();

  @override
  int get pluginApiVersion => 1;

  @override
  int get wireProtocolVersion => 1;

  @override
  Object? validateMethodParams(String method, Object? params) {
    return SourceApiV1Codec.canonicalizeMethodParams(method, params);
  }

  @override
  Object? validateMethodResult(String method, Object? result) {
    return SourceApiV1Codec.canonicalizeMethodResult(method, result);
  }
}
