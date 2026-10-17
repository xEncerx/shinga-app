import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_persistence/src/plugin_database.dart';
import 'package:plugin_host_persistence/src/plugin_host_work_cancelled.dart';
import 'package:plugin_host_persistence/src/plugin_installation_store.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

const _installation = '00000000000000000000000000000001';
const _otherInstallation = '00000000000000000000000000000002';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cold initialization failure retains a terminal physical close failure', () async {
    final fixture = await _StoreFixture.create();
    final initialization = StateError('initialization query failed');
    final closure = StateError('physical cleanup failed');
    fixture.database.initializationFailure = initialization;
    fixture.database.closeFailure = closure;
    await fixture.run(() async {
      await expectLater(fixture.store.execute(_installation, (_) async {}), throwsA(same(closure)));
      expect(fixture.database.liveCount, 1);
      final sidecar = File('${fixture.file(_installation).path}-journal');
      await sidecar.writeAsString('live resource sentinel');
      fixture.database.closeFailure = null;
      await expectLater(fixture.store.execute(_installation, (_) async {}), throwsA(same(closure)));
      await expectLater(fixture.store.retire(_installation), throwsA(same(closure)));
      await expectLater(fixture.store.retire(_installation), throwsA(same(closure)));
      await expectLater(fixture.store.dispose(), throwsA(same(closure)));
      expect(fixture.database.openStarts, 1);
      expect(fixture.database.closeStarts, 1);
      expect(fixture.database.liveCount, 1);
      expect(fixture.file(_installation).existsSync(), isTrue);
      expect(sidecar.readAsStringSync(), 'live resource sentinel');
      fixture.database.closeFailure = closure;
    });
  });

  test('initialization failure with confirmed cleanup permits a later cold open', () async {
    final fixture = await _StoreFixture.create();
    final failure = StateError('initialization query failed');
    fixture.database.initializationFailure = failure;
    await fixture.run(() async {
      await expectLater(fixture.store.execute(_installation, (_) async {}), throwsA(same(failure)));
      expect(fixture.database.liveCount, 0);
      await fixture.store.execute(
        _installation,
        (handle) => _write(handle, 'journal', 'recovered'),
      );
      expect(
        await fixture.store.execute(_installation, (handle) => _read(handle, 'journal')),
        'recovered',
      );
    });
  });

  test('failed retirement close retains authority across retry and shutdown', () async {
    final fixture = await _StoreFixture.create();
    final failure = StateError('physical close failed');
    await fixture.run(() async {
      await fixture.store.execute(_installation, (handle) => _write(handle, 'journal', 'durable'));
      final sidecar = File('${fixture.file(_installation).path}-journal');
      await sidecar.writeAsString('retained until confirmed close');
      fixture.database.closeFailure = failure;

      await expectLater(fixture.store.retire(_installation), throwsA(same(failure)));
      expect(fixture.database.liveCount, 1);
      expect(fixture.file(_installation).existsSync(), isTrue);
      expect(sidecar.existsSync(), isTrue);
      expect(() => fixture.store.execute(_installation, (_) async {}), throwsStateError);

      await expectLater(fixture.store.retire(_installation), throwsA(same(failure)));
      await expectLater(fixture.store.dispose(), throwsA(same(failure)));
      expect(fixture.database.closeStarts, 1);
      expect(fixture.database.closeFinishes, 0);
      expect(fixture.database.liveCount, 1);
      expect(fixture.file(_installation).existsSync(), isTrue);
      expect(sidecar.readAsStringSync(), 'retained until confirmed close');
    });
  });
  test('concurrent cold admissions share one initialized SQLite lifetime', () async {
    final fixture = await _StoreFixture.create();
    final opening = fixture.pauseOpen();
    await fixture.run(() async {
      final databases = <PluginDatabase>[];
      final actions = <String>[];
      Future<String?> append(String suffix) => fixture.store.execute(
        _installation,
        (handle) async {
          databases.add(handle.database);
          actions.add(suffix);
          final previous = await _read(handle, 'journal') ?? '';
          await _write(handle, 'journal', '$previous$suffix');
          return await _read(handle, 'journal');
        },
      );

      final first = append('A');
      await opening.waitUntilEntered();
      final second = append('B');
      final third = append('C');
      expect(actions, isEmpty);
      expect(fixture.database.openStarts, 1);
      expect(fixture.database.closeStarts, 0);

      opening.release();
      expect(await Future.wait([first, second, third]), ['A', 'AB', 'ABC']);
      expect(actions, ['A', 'B', 'C']);
      expect(databases.every((database) => identical(database, databases.first)), isTrue);
      expect(fixture.database.openStarts, 1);
      expect(fixture.database.liveCount, 1);
      expect(fixture.file(_installation).existsSync(), isTrue);

      await fixture.store.dispose();
      expect(fixture.database.closeStarts, 1);
      expect(fixture.database.closeFinishes, 1);
      expect(fixture.database.liveCount, 0);
    });
  });

  test('FIFO work cancels idle closure and gets a fresh idle deadline after draining', () async {
    final fixture = await _StoreFixture.create();
    final active = fixture.barrier();
    await fixture.run(() async {
      await fixture.store.execute(_installation, (handle) => _write(handle, 'journal', 'seed'));
      final entered = <String>[];
      final first = fixture.store.execute(_installation, (handle) async {
        entered.add('A');
        await _write(handle, 'journal', 'A');
        await active.hold();
        return await _read(handle, 'journal');
      });
      await active.waitUntilEntered();
      Future<String?> append(String suffix) => fixture.store.execute(_installation, (handle) async {
        entered.add(suffix);
        final previous = await _read(handle, 'journal');
        await _write(handle, 'journal', '$previous$suffix');
        return await _read(handle, 'journal');
      });
      final second = append('B');
      final third = append('C');

      // Advance the actual Timer boundary, not a wall-clock sleep. The timer
      // armed by the seed action must not close SQLite under admitted work.
      fixture.clock.elapse(const Duration(minutes: 3));
      expect(fixture.database.closeStarts, 0);
      expect(entered, ['A']);
      active.release();
      expect(await Future.wait([first, second, third]), ['A', 'AB', 'ABC']);
      expect(entered, ['A', 'B', 'C']);

      fixture.clock.elapse(const Duration(minutes: 1, seconds: 59));
      expect(fixture.database.closeStarts, 0);
      fixture.clock.elapse(const Duration(seconds: 1));
      await fixture.database.waitForFirstClose();
      expect(fixture.database.closeFinishes, 1);
      expect(fixture.database.liveCount, 0);
      await fixture.store.dispose();
      expect(fixture.database.closeStarts, 1);
    });
  });

  test('a failed SQLite transaction rolls back and does not poison the next action', () async {
    final fixture = await _StoreFixture.create();
    final failing = fixture.barrier();
    final failure = StateError('action failed');
    await fixture.run(() async {
      await fixture.store.execute(_installation, (handle) => _write(handle, 'journal', 'baseline'));
      final failed = fixture.store.execute<void>(
        _installation,
        (handle) => handle.database.transaction(() async {
          await _write(handle, 'journal', 'rolled-back');
          await failing.hold();
          throw failure;
        }),
      );
      final failureObserved = expectLater(failed, throwsA(same(failure)));
      await failing.waitUntilEntered();
      final continued = fixture.store.execute(_installation, (handle) async {
        final retained = await _read(handle, 'journal');
        await _write(handle, 'journal', 'continued');
        return retained;
      });

      failing.release();
      await failureObserved;
      expect(await continued, 'baseline');
      expect(
        await fixture.store.execute(_installation, (handle) => _read(handle, 'journal')),
        'continued',
      );
      expect(fixture.database.openStarts, 1);
      expect(fixture.database.closeStarts, 0);
      await fixture.store.dispose();
      expect(fixture.database.closeFinishes, 1);
    });
  });

  test('idle reopen waits for physical closure and retains the durable SQLite rows', () async {
    final fixture = await _StoreFixture.create();
    final closing = fixture.pauseClose();
    await fixture.run(() async {
      late PluginDatabase original;
      await fixture.store.execute(_installation, (handle) async {
        original = handle.database;
        await _write(handle, 'journal', 'durable');
      });
      fixture.clock.elapse(const Duration(minutes: 2));
      await closing.waitUntilEntered();
      var actionEntered = false;
      final reopened = fixture.store.execute(_installation, (handle) async {
        actionEntered = true;
        expect(handle.database, isNot(same(original)));
        return await _read(handle, 'journal');
      });
      // The already-settled queue tail runs before this microtask barrier. The
      // close boundary remains held until explicitly released below.
      await Future<void>.value();
      expect(actionEntered, isFalse);
      expect(fixture.database.openStarts, 1);
      expect(fixture.database.closeFinishes, 0);

      closing.release();
      expect(await reopened, 'durable');
      expect(fixture.database.events, [
        'open-start',
        'open-ready',
        'close-start',
        'close-finished',
        'open-start',
        'open-ready',
      ]);
      expect(fixture.database.maximumLiveCount, 1);
      expect(fixture.database.liveCount, 1);
      await fixture.store.dispose();
      expect(fixture.database.closeFinishes, 2);
      expect(fixture.database.liveCount, 0);
    });
  });

  test(
    'disposal drains cold-opening and queued actions, awaits close and rejects new work',
    () async {
      final fixture = await _StoreFixture.create();
      final opening = fixture.pauseOpen();
      final active = fixture.barrier();
      final closing = fixture.pauseClose();
      await fixture.run(() async {
        final first = fixture.store.execute(_installation, (handle) async {
          await _write(handle, 'journal', 'A');
          await active.hold();
          return await _read(handle, 'journal');
        });
        await opening.waitUntilEntered();
        final second = fixture.store.execute(_installation, (handle) async {
          final previous = await _read(handle, 'journal');
          await _write(handle, 'journal', '${previous}B');
          return await _read(handle, 'journal');
        });
        final disposing = fixture.store.dispose();
        expect(fixture.store.dispose(), same(disposing));
        var disposed = false;
        final disposalObserved = disposing.then((_) => disposed = true);
        var rejectedActionEntered = false;
        for (final id in [_installation, _otherInstallation]) {
          expect(
            () => fixture.store.execute(id, (_) async {
              rejectedActionEntered = true;
            }),
            throwsStateError,
          );
        }
        expect(disposed, isFalse);
        expect(fixture.database.closeStarts, 0);

        opening.release();
        await active.waitUntilEntered();
        expect(disposed, isFalse);
        expect(fixture.database.closeStarts, 0);
        active.release();
        expect(await Future.wait([first, second]), ['A', 'AB']);
        await closing.waitUntilEntered();
        expect(disposed, isFalse);
        expect(fixture.database.closeFinishes, 0);
        closing.release();
        await disposalObserved;
        expect(disposed, isTrue);
        expect(rejectedActionEntered, isFalse);
        expect(fixture.file(_otherInstallation).existsSync(), isFalse);
        expect(fixture.database.openStarts, 1);
        expect(fixture.database.closeFinishes, 1);
        expect(fixture.database.liveCount, 0);
        fixture.clock.elapse(const Duration(minutes: 3));
        expect(fixture.database.closeStarts, 1);
        expect(() => fixture.store.execute(_installation, (_) async {}), throwsStateError);
        expect(fixture.store.dispose(), same(disposing));
      });
    },
  );

  test('cancellation while waiting for idle close prevents reopening or changing rows', () async {
    final fixture = await _StoreFixture.create();
    final closing = fixture.pauseClose();
    await fixture.run(() async {
      await fixture.store.execute(_installation, (handle) => _write(handle, 'journal', 'retained'));
      fixture.clock.elapse(const Duration(minutes: 2));
      await closing.waitUntilEntered();
      final cancellation = PluginCancellationController();
      var cancelledActionEntered = false;
      final cancelled = fixture.store.execute(
        _installation,
        (handle) async {
          cancelledActionEntered = true;
          await _write(handle, 'journal', 'must-not-persist');
        },
        cancellationToken: cancellation.token,
      );
      final cancellationObserved = expectLater(cancelled, throwsA(isA<PluginHostWorkCancelled>()));
      await Future<void>.value();
      cancellation.cancel();
      closing.release();
      await cancellationObserved;
      expect(cancelledActionEntered, isFalse);
      expect(fixture.database.openStarts, 1);
      expect(fixture.database.closeFinishes, 1);
      expect(fixture.database.liveCount, 0);

      expect(
        await fixture.store.execute(_installation, (handle) => _read(handle, 'journal')),
        'retained',
      );
      expect(fixture.database.openStarts, 2);
      expect(fixture.database.maximumLiveCount, 1);
      await fixture.store.dispose();
      expect(fixture.database.closeFinishes, 2);
    });
  });

  test('a blocked installation does not block a separate database or mix its rows', () async {
    final fixture = await _StoreFixture.create();
    final active = fixture.barrier();
    await fixture.run(() async {
      final first = fixture.store.execute(_installation, (handle) async {
        await _write(handle, 'journal', 'first');
        await active.hold();
        return await _read(handle, 'journal');
      });
      await active.waitUntilEntered();
      final other = await fixture.store
          .execute(_otherInstallation, (handle) async {
            expect(await _read(handle, 'journal'), isNull);
            await _write(handle, 'journal', 'other');
            return await _read(handle, 'journal');
          })
          .timeout(const Duration(seconds: 5));
      expect(other, 'other');
      expect(fixture.database.liveCount, 2);
      expect(fixture.file(_installation).existsSync(), isTrue);
      expect(fixture.file(_otherInstallation).existsSync(), isTrue);
      active.release();
      expect(await first, 'first');
      await fixture.store.dispose();
      expect(fixture.database.closeFinishes, 2);
      expect(fixture.database.liveCount, 0);
    });
  });
}

// Independent SQL oracles target the durable schema rather than a DAO's
// forwarding behavior. All operations still enter through the production store
// and use its real file-backed, background NativeDatabase executor.
Future<void> _write(PluginInstallationHandle handle, String key, String value) =>
    handle.database.customStatement(
      'INSERT INTO plugin_storage_entries ("key", "value") VALUES (?, ?) '
      'ON CONFLICT("key") DO UPDATE SET "value" = excluded."value"',
      [key, jsonEncode(value)],
    );

Future<String?> _read(PluginInstallationHandle handle, String key) async {
  final rows = await handle.database
      .customSelect(
        'SELECT "value" FROM plugin_storage_entries WHERE "key" = ?',
        variables: [Variable<String>(key)],
      )
      .get();
  return rows.isEmpty ? null : jsonDecode(rows.single.read<String>('value')) as String;
}

final class _StoreFixture {
  _StoreFixture(this.directory) : store = PluginInstallationStore(directory);

  final Directory directory;
  final PluginInstallationStore store;
  final database = _DatabaseBoundary();
  final clock = _IdleClock();
  final _barriers = <_Barrier>[];

  static Future<_StoreFixture> create() async {
    final fixture = _StoreFixture(
      await Directory.systemTemp.createTemp('plugin-installation-store-'),
    );
    addTearDown(() async {
      for (final barrier in fixture._barriers) {
        barrier.release();
      }
      try {
        await fixture.store.dispose();
      } on Object catch (error) {
        expect(error, same(fixture.database.closeFailure));
      } finally {
        await fixture.database.releaseFailedClose();
        await fixture.directory.delete(recursive: true);
      }
    });
    return fixture;
  }

  File file(String id) => File('${directory.path}/plugin_$id.sqlite');

  _Barrier barrier() {
    final barrier = _Barrier();
    _barriers.add(barrier);
    return barrier;
  }

  _Barrier pauseOpen() => database.nextOpen = barrier();
  _Barrier pauseClose() => database.nextClose = barrier();

  Future<T> run<T>(Future<T> Function() action) => runZoned(
    action,
    zoneValues: {#pluginHostStorageTransaction: database},
    zoneSpecification: ZoneSpecification(createTimer: clock.createTimer),
  );
}

final class _Barrier {
  final _entered = Completer<void>();
  final _released = Completer<void>();

  Future<void> hold() {
    _entered.complete();
    return _released.future;
  }

  Future<void> waitUntilEntered() => _entered.future.timeout(const Duration(seconds: 5));

  void release() {
    if (!_released.isCompleted) _released.complete();
  }
}

// This existing Drift boundary observes real physical acquisition/release and
// can hold either transition. It never substitutes a database or SQL result.
final class _DatabaseBoundary extends QueryInterceptor {
  final _seen = HashSet<QueryExecutor>.identity();
  final _live = HashSet<QueryExecutor>.identity();
  final _firstCloseFinished = Completer<void>();
  final events = <String>[];
  _Barrier? nextOpen;
  _Barrier? nextClose;
  StateError? closeFailure;
  StateError? initializationFailure;
  QueryExecutor? _failedClose;
  int openStarts = 0;
  int closeStarts = 0;
  int closeFinishes = 0;
  int maximumLiveCount = 0;

  int get liveCount => _live.length;
  Future<void> waitForFirstClose() =>
      _firstCloseFinished.future.timeout(const Duration(seconds: 5));

  Future<void> releaseFailedClose() async {
    final inner = _failedClose;
    if (inner == null) return;
    await inner.close();
    _live.remove(inner);
    _failedClose = null;
  }

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) async {
    if (executor is TransactionExecutor || !_seen.add(executor)) {
      return await executor.ensureOpen(user);
    }
    openStarts++;
    events.add('open-start');
    final pause = nextOpen;
    nextOpen = null;
    if (pause != null) await pause.hold();
    final result = await executor.ensureOpen(user);
    _live.add(executor);
    if (_live.length > maximumLiveCount) maximumLiveCount = _live.length;
    events.add('open-ready');
    return result;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (statement == 'SELECT revision FROM plugin_revisions WHERE id = 1' &&
        initializationFailure != null) {
      final failure = initializationFailure!;
      initializationFailure = null;
      throw failure;
    }
    return await executor.runSelect(statement, args);
  }

  @override
  Future<void> close(QueryExecutor inner) async {
    if (inner is TransactionExecutor) return await inner.close();
    closeStarts++;
    events.add('close-start');
    final pause = nextClose;
    nextClose = null;
    if (pause != null) await pause.hold();
    if (closeFailure case final failure?) {
      _failedClose = inner;
      throw failure;
    }
    await inner.close();
    _live.remove(inner);
    closeFinishes++;
    events.add('close-finished');
    if (!_firstCloseFinished.isCompleted) _firstCloseFinished.complete();
  }
}

// Only the store's contractually fixed two-minute idle Timer is virtualized.
// Native SQLite, isolate messaging, other timers and all futures stay real.
final class _IdleClock {
  Duration _now = Duration.zero;
  final _timers = <_IdleTimer>[];

  Timer createTimer(
    Zone zone,
    ZoneDelegate parent,
    Zone origin,
    Duration duration,
    void Function() callback,
  ) {
    if (duration != const Duration(minutes: 2)) {
      return parent.createTimer(origin, duration, callback);
    }
    final timer = _IdleTimer(origin, callback, _now + duration);
    _timers.add(timer);
    return timer;
  }

  void elapse(Duration duration) {
    _now += duration;
    for (final timer in _timers.toList(growable: false)) {
      if (timer.isActive && timer.deadline <= _now) timer.fire();
    }
  }
}

final class _IdleTimer implements Timer {
  _IdleTimer(this._zone, this._callback, this.deadline);

  final Zone _zone;
  final void Function() _callback;
  final Duration deadline;
  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;
  @override
  int get tick => _tick;
  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) return;
    _active = false;
    _tick = 1;
    _zone.runGuarded(_callback);
  }
}
