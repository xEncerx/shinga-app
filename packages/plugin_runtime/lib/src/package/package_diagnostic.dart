import 'package:plugin_protocol/plugin_protocol.dart';

/// An exact half-open UTF-16 range in the captured source revision.
final class PluginSourceSpan {
  /// Records real parser or AST offsets without inventing line coordinates.
  PluginSourceSpan({required this.offset, required this.length}) {
    if (offset < 0 || length < 0) throw ArgumentError('Invalid source span');
  }

  /// Zero-based UTF-16 start offset.
  final int offset;

  /// UTF-16 range length.
  final int length;
}

/// A safe package/source diagnostic with an explicit package or manifest location.
final class PackageDiagnostic implements PluginDiagnostic {
  /// Creates a diagnostic and rejects locationless public values.
  PackageDiagnostic({
    required this.code,
    required this.severity,
    required this.message,
    this.relativePath,
    this.manifestPath,
    this.sourceSpan,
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
    PluginSourceSpan? sourceSpan,
  }) {
    return PackageDiagnostic(
      code: code,
      severity: DiagnosticSeverity.error,
      message: message,
      relativePath: relativePath,
      manifestPath: manifestPath,
      sourceSpan: sourceSpan,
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

  /// Exact captured source location when the underlying tooling knows it.
  final PluginSourceSpan? sourceSpan;
}
