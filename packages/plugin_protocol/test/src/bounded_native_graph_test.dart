import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

final class _Model {
  _Model(this.child);
  final Object? child;
}

final class _Wrapper {
  _Wrapper(this.value);
  final Object? value;
}

bool _visit(Object value, void Function(Object?) add) {
  if (value is! _Model) return false;
  add(value.child);
  return true;
}

void main() {
  const budget = BoundedNativeGraph(maxBytes: PluginProtocolLimits.maxInvocationInputBytes);

  test('multi-root admission shares a budget and normalizes without charging wrappers', () {
    final shared = _Model('shared');
    final raw = budget.measureRoots([shared, shared], _visit);
    final wrapped = budget.measureRoots(
      [_Wrapper(shared), _Wrapper(shared)],
      _visit,
      normalize: (value) => value is _Wrapper ? value.value : value,
    );
    expect(wrapped, raw);
    expect(
      () => BoundedNativeGraph(maxBytes: raw - 1).measureRoots([shared, shared], _visit),
      throwsA(isA<PluginProtocolException>()),
    );
  });

  test('accounts model fields, non-string map keys and shared references', () {
    final key = _Model('en');
    final shared = _Model('value');
    final small = budget.measure({key: shared}, _visit);
    final larger = budget.measure({
      key: [shared, shared],
    }, _visit);
    expect(larger, greaterThan(small));
  });

  test('rejects cycles and a deeper shared path rather than skipping descendants', () {
    final cycle = <Object?>[];
    cycle.add(cycle);
    expect(() => budget.measure(cycle, _visit), throwsA(isA<PluginProtocolException>()));
    final shared = _Model(_Model('leaf'));
    Object deep = shared;
    for (var i = 0; i < PluginProtocolLimits.maxInvocationPayloadDepth; i++) {
      deep = [deep];
    }
    expect(
      () => budget.measure([deep, shared], _visit),
      throwsA(isA<PluginProtocolException>()),
    );
  });

  test('scalar leaves obey the same exact depth ceiling as containers', () {
    for (final leaf in <Object?>[null, true, 1, 'x']) {
      var exact = leaf;
      for (var i = 0; i < PluginProtocolLimits.maxInvocationPayloadDepth; i++) {
        exact = [exact];
      }
      expect(() => budget.measure(exact, _visit), returnsNormally);
      expect(() => budget.measure([exact], _visit), throwsA(isA<PluginProtocolException>()));
    }
  });

  test('rejects unsupported objects, oversized strings and aggregate payloads', () {
    expect(() => budget.measure(Object(), _visit), throwsA(isA<PluginProtocolException>()));
    expect(
      () => budget.measure('x' * (PluginProtocolLimits.maxStringBytes + 1), _visit),
      throwsA(isA<PluginProtocolException>()),
    );
    expect(
      () => budget.measure(List.filled(5, 'x' * 60000), _visit),
      throwsA(isA<PluginProtocolException>()),
    );
  });
}
