import 'package:plugin_protocol/plugin_http.dart';
import 'package:test/test.dart';

void main() {
  test('HTTP JSON has independent inclusive node and container depth bounds', () {
    final exact = '[${List.filled(PluginHttpLimits.jsonNodes - 1, 'null').join(',')}]';
    expect((decodePluginHttpJson(exact)! as List<Object?>).length, PluginHttpLimits.jsonNodes - 1);
    final over = '[${List.filled(PluginHttpLimits.jsonNodes, 'null').join(',')}]';
    expect(() => decodePluginHttpJson(over), throwsFormatException);
    final deep =
        '${'[' * (PluginHttpLimits.jsonDepth + 1)}0${']' * (PluginHttpLimits.jsonDepth + 1)}';
    expect(decodePluginHttpJson(deep), isA<List<Object?>>());
    final tooDeep = '[$deep]';
    expect(() => decodePluginHttpJson(tooDeep), throwsFormatException);
  });

  test('HTTP JSON null, escaping and immutable nested values remain distinguishable', () {
    expect(decodePluginHttpJson('null'), isNull);
    final value =
        decodePluginHttpJson(r'{"escaped":"[\\\"{}]","nested":[1,null]}')! as Map<String, Object?>;
    expect(value['nested'], [1, null]);
    expect(value.clear, throwsUnsupportedError);
    expect(() => (value['nested']! as List<Object?>).clear(), throwsUnsupportedError);
    for (final invalid in ['{"bad":}', '[1,]', 'Infinity', '1e9999']) {
      expect(() => decodePluginHttpJson(invalid), throwsFormatException);
    }
  });
}
