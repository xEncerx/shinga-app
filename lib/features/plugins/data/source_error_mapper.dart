import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Translates frozen transport failures once without granting codes host authority.
abstract final class SourceErrorMapper {
  /// Returns null only for explicit optional absence, otherwise a sealed failure.
  static SourceFailureReason? fromTransport(PluginError error) {
    if (error.category == PluginErrorCategory.pluginException &&
        error.code == 'source.unsupported') {
      return null;
    }
    final diagnostic = SourceDiagnostic(error.category, error.code);
    final SourceFailureReason reason;
    switch (error.category) {
      case PluginErrorCategory.pluginException:
        reason = switch (error.code) {
          'source.not_found' => SourceNotFound(diagnostic: diagnostic),
          'source.invalid_request' => SourceRequestRejected(diagnostic: diagnostic),
          'source.temporarily_unavailable' => SourceTemporarilyUnavailable(diagnostic: diagnostic),
          'source.rate_limited' => SourceRateLimited(diagnostic: diagnostic),
          _ => SourceProviderFailure(diagnostic: diagnostic),
        };
      case PluginErrorCategory.cancelled:
        reason = SourceCancelled(diagnostic: diagnostic);
      case PluginErrorCategory.timeout:
        reason = SourceTimedOut(diagnostic: diagnostic);
      case PluginErrorCategory.executionLimit:
        reason = SourceResourceLimited(diagnostic: diagnostic);
      case PluginErrorCategory.protocolViolation:
        reason = SourceProtocolFailure(diagnostic: diagnostic);
      case PluginErrorCategory.engineFailure:
        reason = SourceEngineFailure(diagnostic: diagnostic);
      case PluginErrorCategory.hostDenied:
        reason = switch (error.code) {
          'configuration-required' => SourceConfigurationRequired(diagnostic: diagnostic),
          'source.unavailable' => SourceExecutionStopped(diagnostic: diagnostic),
          _ => SourceHostDenied(diagnostic: diagnostic),
        };
    }
    return reason;
  }
}
