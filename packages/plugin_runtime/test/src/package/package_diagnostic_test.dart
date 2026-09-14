import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('package diagnostics require a release-valid explicit location', () {
    expect(
      () => PackageDiagnostic.error(code: 'plugin.test', message: 'Missing location.'),
      throwsArgumentError,
    );
    expect(
      () => PackageDiagnostic.error(
        code: 'plugin.test',
        message: 'Unsafe location.',
        relativePath: '../outside',
      ),
      throwsArgumentError,
    );
    expect(
      PackageDiagnostic.error(
        code: 'plugin.test',
        message: 'Manifest location.',
        manifestPath: const JsonPath.root().field('entry'),
      ).manifestPath.toString(),
      r'$.entry',
    );
  });
}
