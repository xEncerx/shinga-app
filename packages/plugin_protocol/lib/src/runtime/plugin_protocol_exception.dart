/// Reports a safe protocol-validation failure.
final class PluginProtocolException implements Exception {
  /// Creates a failure identified only by [code].
  const PluginProtocolException(this.code);

  /// The stable reason for rejection.
  final String code;

  @override
  String toString() => 'Plugin protocol violation: $code';
}
