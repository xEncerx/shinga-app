import 'package:plugin_protocol/src/runtime/plugin_error.dart';
import 'package:plugin_protocol/src/runtime/plugin_wire_contracts.dart';

/// An immutable codec for one exact internal plugin transport version.
///
/// Implementations are trusted compiled host code and must remain stateless so
/// the same built-in codec can be resolved independently in each isolate.
abstract interface class PluginWireProtocol {
  /// The exact positive wire version implemented by this codec.
  int get version;

  /// Decodes an invocation request for this exact wire version.
  PluginInvocationRequest decodeInvocationRequest(Object? value);

  /// Encodes an invocation request for this exact wire version.
  Map<String, Object?> encodeInvocationRequest(PluginInvocationRequest request);

  /// Decodes a terminal invocation response for this exact wire version.
  PluginInvocationResponse decodeInvocationResponse(Object? value);

  /// Encodes a terminal invocation response for this exact wire version.
  Map<String, Object?> encodeInvocationResponse(PluginInvocationResponse response);

  /// Creates a failed invocation response owned by this wire version.
  PluginInvocationResponse createInvocationFailure(PluginError error);
}
