import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';

void main() {
  group('PluginApiVersion', () {
    test('accepts compatible constraints and rejects incompatible environments', () {
      final compatible = PluginApiVersion.tryParse('>=1.0.0 <2.0.0')!;
      expect(compatible.value, '>=1.0.0 <2.0.0');
      expect(compatible.accepts(), isTrue);
      expect(PluginApiVersion.tryParse('>=2.0.0 <3.0.0')!.accepts(), isFalse);
      expect(PluginApiVersion.tryParse('>=1.1.0 <2.0.0')!.accepts(), isFalse);
    });

    test('checks the documented compatibility matrix against an explicit environment', () {
      final environment = Version(1, 4, 2);
      for (final constraint in ['>=1.2.0 <2.0.0', '>=1.4.0 <2.0.0']) {
        expect(PluginApiVersion.tryParse(constraint)!.accepts(environment), isTrue);
      }
      for (final constraint in ['>=1.5.0 <2.0.0', '>=2.0.0 <3.0.0']) {
        expect(PluginApiVersion.tryParse(constraint)!.accepts(environment), isFalse);
      }
      expect(
        PluginApiVersion.tryParse('>=1.2.0 <2.0.0')!.accepts(Version(2, 0, 0)),
        isFalse,
      );
    });

    test('rejects malformed and empty constraints', () {
      for (final version in ['', ' ', 'not a version', '>=']) {
        expect(PluginApiVersion.tryParse(version), isNull);
      }
    });

    test('compares parsed requirements by their signed value', () {
      expect(
        PluginApiVersion.tryParse('>=1.0.0 <2.0.0'),
        PluginApiVersion.tryParse('>=1.0.0 <2.0.0'),
      );
    });
  });
}
