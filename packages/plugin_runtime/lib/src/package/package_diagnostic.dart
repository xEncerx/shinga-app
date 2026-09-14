import 'package:plugin_protocol/plugin_protocol.dart';

/// A safe package/source diagnostic with an explicit package or manifest location.
final class PackageDiagnostic implements PluginDiagnostic {
  /// Creates a diagnostic and rejects locationless public values.
  PackageDiagnostic({
    required this.code,
    required this.severity,
    required this.message,
    this.relativePath,
    this.manifestPath,
  }) {
    if (relativePath == null && manifestPath == null) {
      throw ArgumentError('A package diagnostic requires a location.');
    }
    if (relativePath != null &&
        relativePath != '.' &&
        !isPortablePluginPackagePath(relativePath!)) {
      throw ArgumentError.value(relativePath, 'relativePath', 'must be package-relative');
    }
  }

  /// Creates an error diagnostic.
  factory PackageDiagnostic.error({
    required DiagnosticCode code,
    required String message,
    String? relativePath,
    JsonPath? manifestPath,
  }) {
    return PackageDiagnostic(
      code: code,
      severity: DiagnosticSeverity.error,
      message: message,
      relativePath: relativePath,
      manifestPath: manifestPath,
    );
  }

  @override
  final DiagnosticCode code;

  @override
  final DiagnosticSeverity severity;

  @override
  final String message;

  /// The package-relative source location when applicable.
  final String? relativePath;

  /// The manifest field location when applicable.
  final JsonPath? manifestPath;
}
