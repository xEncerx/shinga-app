import 'dart:collection';
import 'dart:convert';

import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('stable error identities accept exactly the seven public spellings', () {
    const cases = <PluginErrorCategory, String>{
      PluginErrorCategory.pluginException: 'pluginException',
      PluginErrorCategory.protocolViolation: 'protocolViolation',
      PluginErrorCategory.hostDenied: 'hostDenied',
      PluginErrorCategory.timeout: 'timeout',
      PluginErrorCategory.executionLimit: 'executionLimit',
      PluginErrorCategory.cancelled: 'cancelled',
      PluginErrorCategory.engineFailure: 'engineFailure',
    };
    for (final entry in cases.entries) {
      expect(entry.key.id, entry.value);
      expect(PluginErrorCategory.fromId(entry.value), entry.key);
    }
    expect(PluginErrorCategory.fromId('futureCategory'), isNull);
    expect(PluginErrorCategory.fromId('PluginErrorCategory.timeout'), isNull);
  });

  test('native request admission retains its value and rejects unknown objects', () {
    expect(_request('input').params, 'input');
    expect(() => _request(Object()), throwsA(isA<PluginProtocolException>()));
  });

  test('serialized JSON boundaries retain their exact byte ceilings', () {
    const inputCodec = BoundedJsonCodec(
      maxBytes: 260876,
      hardMaxBytes: 262144,
    );
    const outputCodec = BoundedJsonCodec(
      maxBytes: 262121,
      hardMaxBytes: 262144,
    );
    final input = _payloadForBytes(260876);
    expect(utf8.encode(jsonEncode(inputCodec.validateAndCopy(input))).length, 260876);
    final inputOver = [...input]..[input.length - 1] = '${input.last}a';
    expect(() => inputCodec.validateAndCopy(inputOver), throwsA(isA<PluginProtocolException>()));
    final output = _payloadForBytes(262121);
    expect(utf8.encode(jsonEncode(outputCodec.validateAndCopy(output))).length, 262121);
    final outputOver = [...output]..[output.length - 1] = '${output.last}a';
    expect(() => outputCodec.validateAndCopy(outputOver), throwsA(isA<PluginProtocolException>()));
  });

  test('bounded JSON admits exactly 10000 payload nodes', () {
    // One root, ten arrays, 9000 + 989 scalar values = 10000 payload nodes.
    final exact = <Object?>[
      for (var group = 0; group < 9; group++) List<Object?>.filled(1000, 0),
      List<Object?>.filled(989, 0),
    ];
    final owned = const BoundedJsonCodec(
      maxBytes: 262144,
      hardMaxBytes: 262144,
    ).validateAndCopy(exact);
    for (final capture in <Object? Function(Object?)>[
      const BoundedJsonCodec(maxBytes: 260876, hardMaxBytes: 262144).validateAndCopy,
      const BoundedJsonCodec(maxBytes: 262121, hardMaxBytes: 262144).validateAndCopy,
    ]) {
      expect(capture(exact), exact);
      expect(capture(owned), exact);
      expect(
        () => capture({'child': owned}),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.too_many_nodes',
          ),
        ),
      );
      final over = <Object?>[...exact.take(9), List<Object?>.filled(990, 0)];
      expect(
        () => capture(over),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.too_many_nodes',
          ),
        ),
      );
    }
  });

  test('payload container31 accepts its scalar child but container32 is rejected', () {
    // Root is container0; the 32nd array is container31 and true is at depth32.
    final exact = jsonDecode('${'[' * 32}true${']' * 32}');
    final over = jsonDecode('${'[' * 33}true${']' * 33}');
    const general = BoundedJsonCodec(maxBytes: 1024, hardMaxBytes: 262144);
    final alreadyOwnedOver = general.validateAndCopy(over);
    final alreadyOwnedExact = general.validateAndCopy(exact);
    for (final capture in <Object? Function(Object?)>[
      const BoundedJsonCodec(
        maxBytes: 260876,
        hardMaxBytes: 262144,
        maxContainerDepth: 31,
      ).validateAndCopy,
      const BoundedJsonCodec(
        maxBytes: 262121,
        hardMaxBytes: 262144,
        maxContainerDepth: 31,
      ).validateAndCopy,
    ]) {
      expect(capture(exact), exact);
      expect(capture(alreadyOwnedExact), exact);
      for (final invalid in [
        over,
        alreadyOwnedOver,
        {'child': exact},
        {'child': alreadyOwnedExact},
      ]) {
        expect(
          () => capture(invalid),
          throwsA(
            isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.too_deep'),
          ),
        );
      }
    }
    // Invocation limits must not narrow the original standalone JSON contract.
    expect(general.validateAndCopy(over), over);
  });

  test('terminal outcomes preserve success and failure while JSON rejects invalid data', () {
    const success = PluginInvocationResponse.success(null);
    expect(success.isSuccess, isTrue);
    expect(success.result, isNull);
    expect(success.error, isNull);
    final failure = PluginInvocationResponse.failure(
      PluginError(category: PluginErrorCategory.pluginException, code: 'fixture.failure'),
    );
    expect(failure.isSuccess, isFalse);
    expect(failure.result, isNull);
    expect(failure.error?.code, 'fixture.failure');
    final cycle = <Object?>[];
    cycle.add(cycle);
    for (final capture in <Object? Function(Object?)>[
      const BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144).validateAndCopy,
    ]) {
      for (final invalid in <Object?>[
        Object(),
        () {},
        double.nan,
        {1: true},
        cycle,
      ]) {
        expect(() => capture(invalid), throwsA(isA<PluginProtocolException>()));
      }
    }
  });

  test('bounded JSON rejects changing collection cardinality', () {
    for (final create in <Object? Function()>[
      _ChangingCardinalityList.new,
      _ChangingCardinalityMap.new,
    ]) {
      for (final capture in <Object? Function(Object?)>[
        const BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144).validateAndCopy,
      ]) {
        expect(
          () => capture(create()),
          throwsA(
            isA<PluginProtocolException>().having(
              (error) => error.code,
              'code',
              'json.collection_mutated',
            ),
          ),
        );
      }
    }
  });

  test('bounded JSON captures nested input aliases', () {
    final values = <Object?>['before'];
    final input = <String, Object?>{'values': values};
    final captured = const BoundedJsonCodec(
      maxBytes: 262144,
      hardMaxBytes: 262144,
    ).validateAndCopy(input);
    values.add('after');
    input.clear();
    expect(captured, {
      'values': ['before'],
    });
    expect(() => (captured! as Map<String, Object?>).clear(), throwsUnsupportedError);
    expect(
      () => ((captured! as Map<String, Object?>)['values']! as List<Object?>).clear(),
      throwsUnsupportedError,
    );
  });

  test('captured child metrics remain local after a deeper preceding sibling', () {
    const codec = BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144);
    final captured =
        codec.capture({
              'first': [
                [
                  [
                    [
                      ['deep'],
                    ],
                  ],
                ],
              ],
              'child': [
                ['a'],
              ],
            }).value!
            as Map<String, Object?>;
    final child = const BoundedJsonCodec(
      maxBytes: 7,
      hardMaxBytes: 262144,
    ).capture(captured['child']);
    expect(child.serializedBytes, 7);
    expect(child.nodes, 3);
    expect(child.maxContainerDepth, 1);
    expect(
      () => const BoundedJsonCodec(maxBytes: 6, hardMaxBytes: 262144).capture(captured['child']),
      throwsA(isA<PluginProtocolException>()),
    );
  });

  test('copying a lazy JSON value cannot retain a second-pass mutation', () {
    final copied = const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
    ).validateAndCopy(_ChangingList());

    expect(copied, ['before']);
  });

  test('output seals owned storage and retains independent local metrics', () {
    const codec = BoundedJsonCodec(maxBytes: 47, hardMaxBytes: 262144);
    final output = codec.objectBuilder();
    final items = output.addList(r'é"\')..addScalar('before');
    final leaf = items.addObject()..addScalar('leaf', '🙂');
    final completedLeaf = leaf.finish();
    output.addScalar('count', 1);
    final completed = output.finish();
    final expected = <String, Object?>{
      r'é"\': [
        'before',
        {'leaf': '🙂'},
      ],
      'count': 1,
    };
    expect(utf8.encode(jsonEncode(expected)).length, 47);
    expect(completed, expected);
    final measured = codec.measure(completed);
    expect(measured.serializedBytes, 47);
    expect(measured.nodes, 6);
    expect(measured.maxContainerDepth, 2);
    final measuredLeaf = codec.measure(completedLeaf);
    expect(measuredLeaf.serializedBytes, 15);
    expect(measuredLeaf.nodes, 2);
    expect(measuredLeaf.maxContainerDepth, 0);
    expect(() => output.addScalar('late', 1), throwsStateError);
    expect(() => items.addScalar('late'), throwsStateError);
    expect(() => leaf.addScalar('late', true), throwsStateError);
    expect(completed.clear, throwsUnsupportedError);
    expect(() => (completed[r'é"\']! as List<Object?>).clear(), throwsUnsupportedError);
    expect(completedLeaf.clear, throwsUnsupportedError);

    final tooSmall = const BoundedJsonCodec(maxBytes: 46, hardMaxBytes: 262144).objectBuilder();
    final smallItems = tooSmall.addList(r'é"\')..addScalar('before');
    smallItems.addObject().addScalar('leaf', '🙂');
    expect(
      () => tooSmall.addScalar('count', 1),
      throwsA(
        isA<PluginProtocolException>().having(
          (error) => error.code,
          'code',
          'json.serialized_too_large',
        ),
      ),
    );
  });

  test('output allows scalar JSON at depth 32 but rejects a deeper container', () {
    const codec = BoundedJsonCodec(maxBytes: 1024, hardMaxBytes: 262144);
    final root = codec.objectBuilder();
    var current = root;
    for (var index = 0; index < 16; index++) {
      current = current.addList('child').addObject();
    }
    current.addJson('end', true);
    expect(
      () => current.addList('tooDeep'),
      throwsA(
        isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.too_deep'),
      ),
    );
    final measured = codec.measure(root.finish());
    expect(measured.nodes, 34);
    expect(measured.maxContainerDepth, 32);
  });

  test('output admits node 10000 and rejects node 10001 across sibling arrays', () {
    const codec = BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144);
    final root = codec.objectBuilder();
    BoundedJsonListBuilder? last;
    for (var group = 0; group < 10; group++) {
      final items = root.addList('g$group');
      final count = group == 9 ? 989 : 1000;
      for (var index = 0; index < count; index++) {
        items.addScalar(0);
      }
      last = items;
    }
    expect(
      () => last!.addScalar(0),
      throwsA(
        isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.too_many_nodes'),
      ),
    );
    expect(codec.measure(root.finish()).nodes, 10000);
  });

  test('output captures arbitrary input once and rejects cycles and non-finite numbers', () {
    const codec = BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144);
    final root = codec.objectBuilder()..addJson('changing', _ChangingList());
    final source = <String, Object?>{
      'nested': <Object?>['before'],
    };
    root.addJson('owned', source);
    (source['nested']! as List<Object?>).add('after');
    source.clear();
    final cycle = <Object?>[];
    cycle.add(cycle);
    expect(
      () => root.addJson('cycle', cycle),
      throwsA(isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.cycle')),
    );
    for (final number in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => root.addScalar('invalid', number), throwsA(isA<PluginProtocolException>()));
    }
    expect(root.finish(), {
      'changing': ['before'],
      'owned': {
        'nested': ['before'],
      },
    });
  });

  test('cached subtrees retain local limits when reused through capture and output', () {
    const codec = BoundedJsonCodec(maxBytes: 1024, hardMaxBytes: 262144);
    final captured =
        codec.capture({
              'deep': [
                [
                  [
                    [0],
                  ],
                ],
              ],
              'leaf': [
                ['a'],
              ],
            }).value!
            as Map<String, Object?>;
    final leaf = captured['leaf'];
    const local = BoundedJsonCodec(maxBytes: 7, hardMaxBytes: 262144, maxContainerDepth: 1);
    expect(local.validateAndCopy(leaf), same(leaf));
    expect(local.capture(leaf).value, same(leaf));
    expect(local.measure(leaf), (serializedBytes: 7, nodes: 3, maxContainerDepth: 1));
    const strict = BoundedJsonCodec(maxBytes: 1024, hardMaxBytes: 262144, maxContainerDepth: 0);
    for (final admit in <Object? Function(Object?)>[
      strict.validateAndCopy,
      strict.capture,
      strict.measure,
    ]) {
      expect(
        () => admit(leaf),
        throwsA(
          isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.too_deep'),
        ),
      );
    }
    final output =
        const BoundedJsonCodec(
            maxBytes: 32,
            hardMaxBytes: 262144,
            maxContainerDepth: 2,
          ).objectBuilder()
          ..addJson('left', leaf)
          ..addJson('right', leaf);
    final result = output.finish();
    expect(result, {
      'left': [
        ['a'],
      ],
      'right': [
        ['a'],
      ],
    });
    expect(result['left'], same(leaf));
    expect(result['right'], same(leaf));
    expect(codec.measure(result), (serializedBytes: 32, nodes: 7, maxContainerDepth: 2));
    expect(output.finish(), same(result));
    expect(() => (leaf! as List<Object?>).clear(), throwsUnsupportedError);
  });

  test('stricter output depth keeps scalar admission and failed-child accounting exact', () {
    const codec = BoundedJsonCodec(maxBytes: 1024, hardMaxBytes: 262144, maxContainerDepth: 0);
    final output = codec.objectBuilder()..addJson('value', true);
    expect(
      () => output.addJson('child', []),
      throwsA(
        isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.too_deep'),
      ),
    );
    final cycle = <Object?>[];
    cycle.add(cycle);
    // Opaque child validity still precedes the enclosing depth check.
    expect(
      () => output.addJson('cycle', cycle),
      throwsA(isA<PluginProtocolException>().having((error) => error.code, 'code', 'json.cycle')),
    );
    output.addScalar('next', 0);
    final result = output.finish();
    expect(result, {'value': true, 'next': 0});
    expect(codec.measure(result), (serializedBytes: 23, nodes: 3, maxContainerDepth: 0));
    expect(() => output.addScalar('late', Object()), throwsStateError);
  });

  test('generic admission rejects hostile lengths before reading their contents', () {
    const codec = BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144);
    for (final admit in <Object? Function(Object?)>[
      codec.measure,
      codec.capture,
      codec.validateAndCopy,
    ]) {
      for (final length in [-1, 1001]) {
        final code = length < 0 ? 'json.collection_mutated' : 'json.collection_too_large';
        for (final value in <Object?>[
          _DeclaredLengthList(length),
          _DeclaredEntriesMap(length, const []),
        ]) {
          expect(
            () => admit(value),
            throwsA(isA<PluginProtocolException>().having((error) => error.code, 'code', code)),
          );
        }
      }
    }
  });

  test('generic admission rejects inconsistent entry streams without collapsing keys', () {
    const codec = BoundedJsonCodec(maxBytes: 262144, hardMaxBytes: 262144);
    for (final admit in <Object? Function(Object?)>[
      codec.measure,
      codec.capture,
      codec.validateAndCopy,
      (value) {
        codec.objectBuilder().addJson('child', value);
        return null;
      },
    ]) {
      for (final value in [
        _DeclaredEntriesMap(2, const [MapEntry('one', 1)]),
        _DeclaredEntriesMap(1, const [MapEntry('one', 1), MapEntry('two', 2)]),
        _DeclaredEntriesMap(2, const [MapEntry('one', 1), MapEntry('one', 2)]),
        _ChangingCardinalityList(),
        _ChangingCardinalityMap(),
      ]) {
        expect(
          () => admit(value),
          throwsA(
            isA<PluginProtocolException>().having(
              (error) => error.code,
              'code',
              'json.collection_mutated',
            ),
          ),
        );
      }
      final failure = StateError('hostile getter');
      expect(() => admit(_ThrowingJsonMap(failure)), throwsA(same(failure)));
    }
  });

  test('string admission matches independent JSON bytes across escape boundaries', () {
    final ascii = String.fromCharCodes([for (var unit = 32; unit < 128; unit++) unit]);
    for (final value in [ascii, '', 'plain', '"\\\n', '\u001f\u007f\u0080', 'é🙂', '\ud800']) {
      final expected = utf8.encode(jsonEncode(value)).length;
      final exact = BoundedJsonCodec(maxBytes: expected, hardMaxBytes: 262144);
      expect(exact.capture(value).serializedBytes, expected);
      expect(exact.validateAndCopy(value), value);
      if (expected > 1) {
        final over = BoundedJsonCodec(maxBytes: expected - 1, hardMaxBytes: 262144);
        expect(
          () => over.validateAndCopy(value),
          throwsA(
            isA<PluginProtocolException>().having(
              (error) => error.code,
              'code',
              'json.serialized_too_large',
            ),
          ),
        );
      }
    }
  });

  test('scalar fast paths keep exact escaped UTF8 bytes and reject unsafe numbers', () {
    const codec = BoundedJsonCodec(maxBytes: 8, hardMaxBytes: 262144);
    const scalar = 'é\n🙂';
    // Quotes2 + é2 + escaped newline2 + supplementary codepoint4 = 10 bytes.
    const exact = BoundedJsonCodec(maxBytes: 10, hardMaxBytes: 262144);
    expect(exact.measure(scalar), (serializedBytes: 10, nodes: 1, maxContainerDepth: -1));
    expect(exact.capture(scalar).value, scalar);
    expect(exact.serializedBytes(scalar), 10);
    for (final admit in <Object? Function(Object?)>[
      codec.measure,
      codec.capture,
      codec.validateAndCopy,
      codec.serializedBytes,
    ]) {
      expect(
        () => admit(scalar),
        throwsA(
          isA<PluginProtocolException>().having(
            (error) => error.code,
            'code',
            'json.serialized_too_large',
          ),
        ),
      );
      for (final value in [double.nan, double.infinity, double.negativeInfinity]) {
        expect(
          () => admit(value),
          throwsA(
            isA<PluginProtocolException>().having(
              (error) => error.code,
              'code',
              'json.number_not_finite',
            ),
          ),
        );
      }
      for (final value in [9007199254740992, -9007199254740992]) {
        expect(
          () => admit(value),
          throwsA(
            isA<PluginProtocolException>().having(
              (error) => error.code,
              'code',
              'json.integer_not_js_safe',
            ),
          ),
        );
      }
    }
  });
}

CapturedPluginInvocationRequest _request(Object? params) => CapturedPluginInvocationRequest(
  invocationId: 'invoke-1',
  pluginId: 'example.source',
  pluginVersion: '1.0.0',
  visitModel: (_, _) => false,
  method: 'search',
  params: params,
);

List<String> _payloadForBytes(int bytes) {
  const overhead = 16; // Five quoted ASCII strings, four commas, two brackets.
  final chunk = (bytes - overhead) ~/ 5;
  final result = [for (var index = 0; index < 5; index++) 'a' * chunk];
  result[4] += 'a' * (bytes - overhead - 5 * chunk);
  return result;
}

final class _ChangingList extends ListBase<Object?> {
  var _reads = 0;

  @override
  int get length => 1;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index != 0) throw RangeError.index(index, this);
    _reads += 1;
    return _reads == 1 ? 'before' : 'late';
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingCardinalityList extends ListBase<Object?> {
  var _expanded = false;

  @override
  int get length => _expanded ? 2 : 1;

  @override
  set length(int value) => throw UnsupportedError('fixed test fixture');

  @override
  Object? operator [](int index) {
    if (index == 0) {
      _expanded = true;
      return 'first';
    }
    if (index == 1) return 'second';
    throw RangeError.index(index, this);
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }
}

final class _ChangingCardinalityMap extends MapBase<Object?, Object?> {
  var _expanded = false;

  @override
  int get length => _expanded ? 2 : 1;

  @override
  Iterable<Object?> get keys => _expanded ? const ['first', 'second'] : const ['first'];

  @override
  Object? operator [](Object? key) {
    if (key == 'first') {
      _expanded = true;
      return 'first';
    }
    if (key == 'second') return 'second';
    return null;
  }

  @override
  void operator []=(Object? key, Object? value) {
    throw UnsupportedError('fixed test fixture');
  }

  @override
  void clear() => throw UnsupportedError('fixed test fixture');

  @override
  Object? remove(Object? key) => throw UnsupportedError('fixed test fixture');
}

final class _DeclaredLengthList extends ListBase<Object?> {
  _DeclaredLengthList(this._length);
  final int _length;
  @override
  int get length => _length;
  @override
  set length(int value) => throw UnsupportedError('fixed fixture');
  @override
  Object? operator [](int index) => throw StateError('contents must not be read');
  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixed fixture');
}

final class _DeclaredEntriesMap extends MapBase<Object?, Object?> {
  _DeclaredEntriesMap(this._length, this._entries);
  final int _length;
  final List<MapEntry<Object?, Object?>> _entries;
  @override
  int get length => _length;
  @override
  Iterable<MapEntry<Object?, Object?>> get entries => _entries;
  @override
  Iterable<Object?> get keys => _entries.map((entry) => entry.key);
  @override
  Object? operator [](Object? key) => throw StateError('entries own the fixture values');
  @override
  void operator []=(Object? key, Object? value) => throw UnsupportedError('fixed fixture');
  @override
  void clear() => throw UnsupportedError('fixed fixture');
  @override
  Object? remove(Object? key) => throw UnsupportedError('fixed fixture');
}

final class _ThrowingJsonMap extends MapBase<Object?, Object?> {
  _ThrowingJsonMap(this.failure);
  final StateError failure;
  @override
  int get length => 1;
  @override
  Iterable<Object?> get keys => const ['value'];
  @override
  Object? operator [](Object? key) => throw failure;
  @override
  void operator []=(Object? key, Object? value) => throw UnsupportedError('fixed fixture');
  @override
  void clear() => throw UnsupportedError('fixed fixture');
  @override
  Object? remove(Object? key) => throw UnsupportedError('fixed fixture');
}
