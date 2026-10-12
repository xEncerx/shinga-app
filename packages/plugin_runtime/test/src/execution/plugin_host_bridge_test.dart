import 'dart:collection';
import 'dart:convert';

import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('native operation lookup accepts only the externally specified IDs', () {
    const cases = <String, PluginHostOperation>{
      'settings.get': PluginHostOperation.settingsGet,
      'runtime.info': PluginHostOperation.runtimeInfo,
      'storage.get': PluginHostOperation.storageGet,
      'storage.set': PluginHostOperation.storageSet,
      'storage.remove': PluginHostOperation.storageRemove,
      'storage.has': PluginHostOperation.storageHas,
      'storage.batch': PluginHostOperation.storageBatch,
      'http.send': PluginHostOperation.httpSend,
      'logger.write': PluginHostOperation.loggerWrite,
    };
    for (final entry in cases.entries) {
      expect(PluginHostOperation.fromId(entry.key), entry.value);
      expect(entry.value.id, entry.key);
    }
    for (final id in [
      'storageGet',
      'PluginHostOperation.storageGet',
      'storage.Get',
      'storage.get ',
      'httpSend',
      'PluginHostOperation.httpSend',
      'http.Send',
      'http.send ',
      'http.request',
      'future',
    ]) {
      expect(PluginHostOperation.fromId(id), isNull);
    }
    final read = PluginStorageCommand.fromNative(PluginHostOperation.fromId('storage.get')!, {
      'key': 'saved',
    });
    expect(read, isA<PluginStorageRead>().having((read) => read.key, 'key', 'saved'));
  });

  test('independent native log spellings select their exact levels and reject aliases', () {
    const levels = <String, PluginHostLogLevel>{
      'debug': PluginHostLogLevel.debug,
      'info': PluginHostLogLevel.info,
      'warn': PluginHostLogLevel.warn,
      'error': PluginHostLogLevel.error,
    };
    for (final entry in levels.entries) {
      expect(
        PluginHostLog.fromNative({'level': entry.key, 'message': 'safe', 'details': null})!.level,
        entry.value,
      );
      expect(entry.value.id, entry.key);
    }
    for (final id in ['warning', 'INFO', 'PluginHostLogLevel.debug', 'future']) {
      expect(PluginHostLog.fromNative({'level': id, 'message': 'safe', 'details': null}), isNull);
    }
  });

  test('host and native log admission share bounds and own immutable details', () {
    final details = <Object?>['owned'];
    final entry = PluginHostLog.tryCreate(
      level: PluginHostLogLevel.error,
      message: 'é' * 1024,
      details: details,
    )!;
    details.add('late');
    expect(entry.level, PluginHostLogLevel.error);
    expect(entry.details, ['owned']);
    expect(() => (entry.details! as List<Object?>).add('changed'), throwsUnsupportedError);
    final cyclic = <Object?>[];
    cyclic.add(cyclic);
    for (final (message, value) in <(String, Object?)>[
      ('é' * 1025, null),
      ('x' * 2049, null),
      ('safe', Object()),
      ('safe', double.infinity),
      ('safe', cyclic),
      ('safe', {'large': 'x' * 8192}),
    ]) {
      expect(
        PluginHostLog.tryCreate(level: PluginHostLogLevel.error, message: message, details: value),
        isNull,
      );
      expect(
        PluginHostLog.fromNative({'level': 'error', 'message': message, 'details': value}),
        isNull,
      );
    }
  });

  test('received batch controls remain the first value even when later reads change them', () {
    final method = _ChangingMethod();
    final command =
        PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
              'operations': [method],
            })
            as PluginStorageWrite;
    expect(method['method'], 'erase');
    final put = command.mutations.single as PluginStoragePut;
    expect(put.key, 'saved');
    expect(put.encodedValue, '{"nested":[1,2]}');
    expect(command.mutations.clear, throwsUnsupportedError);

    final operations = _ChangingOperationList();
    final captured =
        PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
              'operations': operations,
            })
            as PluginStorageWrite;
    expect(operations[0], {'method': 'set', 'key': 'later', 'value': 'later'});
    final first = captured.mutations.single as PluginStoragePut;
    expect(first.key, 'first');
    expect(first.encodedValue, '"first"');
  });

  test('shape failures precede opaque JSON failures while valid shape checks JSON before keys', () {
    final cycle = <Object?>[];
    cycle.add(cycle);
    expect(
      () => PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
        'key': '',
        'value': cycle,
        'unknown': true,
      }),
      _protocol('host_call.protocol_invalid'),
    );
    expect(
      () => PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
        'operations': [
          {'method': 'set', 'key': '', 'value': cycle},
          {'method': 'erase', 'key': 'later'},
        ],
      }),
      _protocol('host_call.protocol_invalid'),
    );
    expect(
      () => PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
        'key': '',
        'value': cycle,
      }),
      _protocol('json.cycle'),
    );
    final invalidKey =
        PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
              'key': '',
              'value': 'a' * 32767,
            })
            as PluginStorageRejected;
    expect(invalidKey.error, PluginStorageFailureCode.invalidKey);
    final count =
        PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
              'operations': List.generate(65, (_) => {'method': 'erase'}),
            })
            as PluginStorageRejected;
    expect(count.error, PluginStorageFailureCode.invalidValue);
  });

  test('oversized batches still reject unsafe JSON before the catchable count error', () {
    final cycle = <Object?>[];
    cycle.add(cycle);
    for (final unsafe in [cycle, double.nan, Object()]) {
      expect(
        () => PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, {
          'operations': [
            ...List.generate(64, (_) => {'method': 'remove', 'key': 'safe'}),
            {'method': 'erase', 'key': '', 'value': unsafe},
          ],
        }),
        throwsA(isA<PluginProtocolException>()),
      );
    }
  });

  test('direct prepared puts own one encoding and account for escaped aggregate framing', () {
    final value = <String, Object?>{
      'nested': <Object?>['é\n'],
    };
    final mutation = PluginStorageMutation.put('q"', value) as PluginStoragePut;
    (value['nested']! as List<Object?>).clear();
    expect(mutation.encodedValue, r'{"nested":["é\n"]}');
    expect(mutation.keyBytes, 2);
    expect(mutation.valueBytes, 19);
    final input = <PluginStorageMutation>[mutation];
    final command = PluginStorageCommand.batch(input) as PluginStorageWrite;
    input.clear();
    expect(command.mutations.single, same(mutation));
    expect(command.mutations.clear, throwsUnsupportedError);
    for (final extra in [0, 1]) {
      // Payload: root17 + separators8 + first56 + seven32804 + last32351.
      // Frame: 65 + JSON "i" (3) + callId1 + operation15 = 84.
      final framed = PluginStorageCommand.batch([
        mutation,
        for (var index = 0; index < 7; index++) PluginStorageMutation.put('k$index', 'a' * 32766),
        PluginStorageMutation.put('k7', 'a' * (32313 + extra)),
      ]);
      if (extra == 0) {
        PluginHostBridgeProtocol.requireCallResources('i', 1, framed);
      } else {
        expect(
          () => PluginHostBridgeProtocol.requireCallResources('i', 1, framed),
          _protocol('host_call.payload_invalid'),
        );
      }
    }
  });

  test('log ingress receives controls once and owns details without accepting extra fields', () {
    final details = <Object?>[1];
    final raw = _ReceivedLog(details);
    final entry = PluginHostLog.fromNative(raw)!;
    expect(raw.reads, {'level': 1, 'message': 1, 'details': 1});
    details.add(2);
    expect(entry.level, PluginHostLogLevel.info);
    expect(entry.message, 'first');
    expect(entry.details, [1]);
    expect(() => (entry.details! as List<Object?>).add(3), throwsUnsupportedError);
    expect(PluginHostLog.fromNative({'level': 'info', 'message': 'text', 'extra': null}), isNull);
  });

  test('changing a parent cardinality during value capture is terminal', () {
    final payload = <String, Object?>{'key': 'saved'};
    payload['value'] = _MutatingValue(() => payload.remove('key'));
    expect(
      () => PluginStorageCommand.fromNative(PluginHostOperation.storageSet, payload),
      _protocol('host_call.payload_invalid'),
    );
  });

  test('native puts preserve independent UTF-8, escaped JSON and inclusive value limits', () {
    final command =
        PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
              'key': 'q"',
              'value': 'é\n',
            })
            as PluginStorageWrite;
    final put = command.mutations.single as PluginStoragePut;
    expect(put.keyBytes, 2);
    expect(put.encodedValue, r'"é\n"');
    expect(put.valueBytes, 6);
    final exact =
        PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
              'key': 'saved',
              'value': 'a' * 32766,
            })
            as PluginStorageWrite;
    expect((exact.mutations.single as PluginStoragePut).valueBytes, 32768);
    final over =
        PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
              'key': 'saved',
              'value': 'a' * 32767,
            })
            as PluginStorageRejected;
    expect(over.error, PluginStorageFailureCode.invalidValue);
  });

  test('native call includes independent framing at exact and one-over aggregate byte limits', () {
    for (final extra in [0, 1]) {
      // 65 frame bytes + JSON "i" (3) + callId 1 (1) + "storage.batch" (15) = 84.
      // Payload: 17 + 7 separators + eight (32 + JSON key of 4) + value bytes.
      final payload = {
        'operations': [
          for (var index = 0; index < 8; index++)
            {
              'method': 'set',
              'key': 'k$index',
              'value': 'a' * ((index < 7 ? 32768 : 32372 + extra) - 2),
            },
        ],
      };
      expect(utf8.encode(jsonEncode(payload)).length, 262060 + extra);
      final command = PluginStorageCommand.fromNative(PluginHostOperation.storageBatch, payload);
      if (extra == 0) {
        PluginHostBridgeProtocol.requireCallResources('i', 1, command);
      } else {
        expect(
          () => PluginHostBridgeProtocol.requireCallResources('i', 1, command),
          _protocol('host_call.payload_invalid'),
        );
      }
    }
  });

  test('native call reserves framing nodes and depth without synthetic maps', () {
    for (final extra in [0, 1]) {
      // Value: root + 10 arrays + 9982/9983 scalars. Payload adds 2, frame adds 5.
      final forest = [
        for (var index = 0; index < 10; index++)
          List<int>.filled(index < 9 ? 1000 : 982 + extra, 0),
      ];
      final nodes = PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
        'key': 'saved',
        'value': forest,
      });
      Object? nested = 0;
      for (var index = 0; index < 31 + extra; index++) {
        nested = [nested];
      }
      final depth = PluginStorageCommand.fromNative(PluginHostOperation.storageSet, {
        'key': 'saved',
        'value': nested,
      });
      for (final command in [nodes, depth]) {
        if (extra == 0) {
          PluginHostBridgeProtocol.requireCallResources('i', 1, command);
        } else {
          expect(
            () => PluginHostBridgeProtocol.requireCallResources('i', 1, command),
            _protocol('host_call.payload_invalid'),
          );
        }
      }
    }
  });

  test('native replies own data and preserve the inclusive reply frame byte limit', () {
    final input = <String, Object?>{
      'nested': <Object?>[1],
    };
    final captured = PluginStorageSuccess(input);
    (input['nested']! as List<Object?>).add(2);
    expect(captured.value, {
      'nested': [1],
    });
    expect(() => (captured.value! as Map<String, Object?>).clear(), throwsUnsupportedError);
    for (final extra in [0, 1]) {
      // Frame 52 + JSON "i" (3) + callId (1) + success wrapper 10 = 66.
      // Five JSON strings contribute 16 punctuation bytes around 262062 chars.
      final value = ['a' * 60000, 'a' * 60000, 'a' * 60000, 'a' * 60000, 'a' * (22062 + extra)];
      expect(utf8.encode(jsonEncode(value)).length, 262078 + extra);
      final outcome = PluginStorageSuccess(value);
      if (extra == 0) {
        PluginHostBridgeProtocol.requireReplyResources('i', 1, outcome);
      } else {
        expect(
          () => PluginHostBridgeProtocol.requireReplyResources('i', 1, outcome),
          _protocol('host_call.response_invalid'),
        );
      }
    }
  });

  test('reply aggregate reserves both frame nodes and wrapper depth', () {
    for (final extra in [0, 1]) {
      // Value root + 10 arrays + 9984/9985 scalars, then five frame nodes.
      final nodes = PluginStorageSuccess([
        for (var index = 0; index < 10; index++)
          List<int>.filled(index < 9 ? 1000 : 984 + extra, 0),
      ]);
      Object? nested = 0;
      for (var index = 0; index < 31 + extra; index++) {
        nested = [nested];
      }
      final depth = PluginStorageSuccess(nested);
      for (final outcome in [nodes, depth]) {
        if (extra == 0) {
          PluginHostBridgeProtocol.requireReplyResources('i', 1, outcome);
        } else {
          expect(
            () => PluginHostBridgeProtocol.requireReplyResources('i', 1, outcome),
            _protocol('host_call.response_invalid'),
          );
        }
      }
    }
  });
}

Matcher _protocol(String code) =>
    throwsA(isA<PluginProtocolException>().having((error) => error.code, 'code', code));

final class _ChangingMethod extends MapBase<String, Object?> {
  int _reads = 0;
  @override
  Iterable<String> get keys => const ['method', 'key', 'value'];
  @override
  Object? operator [](Object? key) => switch (key) {
    'method' => ++_reads == 1 ? 'set' : 'erase',
    'key' => 'saved',
    'value' => {
      'nested': [1, 2],
    },
    _ => null,
  };
  @override
  void operator []=(String key, Object? value) => throw UnsupportedError('fixture');
  @override
  void clear() => throw UnsupportedError('fixture');
  @override
  Object? remove(Object? key) => throw UnsupportedError('fixture');
}

final class _ChangingOperationList extends ListBase<Object?> {
  int _reads = 0;
  @override
  int get length => 1;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  Object? operator [](int index) => ++_reads == 1
      ? {'method': 'set', 'key': 'first', 'value': 'first'}
      : {'method': 'set', 'key': 'later', 'value': 'later'};
  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}

final class _MutatingValue extends ListBase<Object?> {
  _MutatingValue(this._mutate);
  final void Function() _mutate;
  @override
  int get length => 1;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  Object? operator [](int index) {
    _mutate();
    return 1;
  }

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('fixture');
}

final class _ReceivedLog extends MapBase<String, Object?> {
  _ReceivedLog(this.details);
  final List<Object?> details;
  final Map<String, int> reads = {};
  @override
  Iterable<String> get keys => const ['level', 'message', 'details'];
  @override
  Object? operator [](Object? key) {
    if (key is! String) return null;
    final count = reads.update(key, (count) => count + 1, ifAbsent: () => 1);
    return switch (key) {
      'level' => count == 1 ? 'info' : 'fatal',
      'message' => count == 1 ? 'first' : 'later',
      'details' => details,
      _ => null,
    };
  }

  @override
  void operator []=(String key, Object? value) => throw UnsupportedError('fixture');
  @override
  void clear() => throw UnsupportedError('fixture');
  @override
  Object? remove(Object? key) => throw UnsupportedError('fixture');
}
