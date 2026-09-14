import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('NetworkHostPattern exact hosts', () {
    test('normalizes host casing', () {
      final pattern = NetworkHostPattern.tryParse('API.Example.COM')!;

      expect(pattern.host, 'api.example.com');
      expect(pattern.includeSubdomains, isFalse);
      expect(pattern.toString(), 'api.example.com');
    });
  });

  group('NetworkHostPattern wildcard hosts', () {
    test('stores a normalized host separately from wildcard behavior', () {
      final pattern = NetworkHostPattern.tryParse('*.Example.COM')!;

      expect(pattern.host, 'example.com');
      expect(pattern.includeSubdomains, isTrue);
      expect(pattern.toString(), '*.example.com');
    });
  });

  group('NetworkHostPattern validation', () {
    test('rejects unsafe and malformed patterns', () {
      const invalidPatterns = [
        '',
        '*',
        '*.*',
        'https://example.com',
        'example.com/path',
        'example.com:8080',
        '../example.com',
        'example..com',
        '-example.com',
        'example.com-',
        'example_com',
        'K.example',
      ];

      for (final pattern in invalidPatterns) {
        expect(NetworkHostPattern.tryParse(pattern), isNull, reason: pattern);
      }
    });

    test('compares normalized patterns by value', () {
      expect(
        NetworkHostPattern.tryParse('*.EXAMPLE.COM'),
        NetworkHostPattern.tryParse('*.example.com'),
      );
      expect(
        NetworkHostPattern.tryParse('example.com'),
        isNot(NetworkHostPattern.tryParse('*.example.com')),
      );
    });
  });
}
