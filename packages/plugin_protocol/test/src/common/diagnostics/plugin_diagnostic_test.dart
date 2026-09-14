import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PluginDiagnostic', () {
    test('is implemented by manifest diagnostics', () {
      const manifest = ManifestDiagnostic(
        code: 'manifest.test',
        severity: DiagnosticSeverity.warning,
        path: JsonPath.root(),
        message: 'Manifest warning.',
      );
      expect(<PluginDiagnostic>[manifest], hasLength(1));
    });

    test('reports whether an iterable contains errors', () {
      const warning = ManifestDiagnostic(
        code: 'manifest.warning',
        severity: DiagnosticSeverity.warning,
        path: JsonPath.root(),
        message: 'Warning.',
      );
      const error = ManifestDiagnostic(
        code: 'manifest.error',
        severity: DiagnosticSeverity.error,
        path: JsonPath.root(),
        message: 'Error.',
      );

      expect(const <PluginDiagnostic>[].hasErrors, isFalse);
      expect(const <ManifestDiagnostic>[warning].hasErrors, isFalse);
      expect(<PluginDiagnostic>[warning, error].hasErrors, isTrue);
    });
  });
}
