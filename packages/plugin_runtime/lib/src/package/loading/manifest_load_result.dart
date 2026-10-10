import 'package:plugin_protocol/plugin_protocol.dart';

/// The authoritative outcome of strict manifest decoding.
sealed class ManifestLoadResult {
  /// Owns diagnostics in reporting order.
  ManifestLoadResult(List<PluginDiagnostic> diagnostics)
    : diagnostics = List.unmodifiable(diagnostics);

  /// Package and manifest diagnostics in reporting order.
  final List<PluginDiagnostic> diagnostics;

  /// Whether strict decoding produced a valid manifest.
  bool get isSuccess => this is ManifestLoadSuccess;
}

/// A decoded manifest with no error diagnostics.
final class ManifestLoadSuccess extends ManifestLoadResult {
  /// Rejects contradictory successful outcomes.
  ManifestLoadSuccess(this.manifest, List<PluginDiagnostic> diagnostics) : super(diagnostics) {
    if (this.diagnostics.hasErrors) throw ArgumentError('Successful manifest contains errors');
  }

  /// The successfully decoded manifest.
  final PluginManifest manifest;
}

/// A failed load containing at least one error and no partial manifest.
final class ManifestLoadFailure extends ManifestLoadResult {
  /// Rejects a failure with no reported cause.
  ManifestLoadFailure(super.diagnostics) {
    if (!diagnostics.hasErrors) throw ArgumentError('Failed manifest has no error');
  }
}
