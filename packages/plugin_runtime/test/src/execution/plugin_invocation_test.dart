import 'dart:async';

import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('scheduler applies per-plugin FIFO and cross-plugin round robin', () async {
    final scheduler = PluginInvocationScheduler(
      maxConcurrent: 1,
      maxQueued: 4,
      maxQueuedPerPlugin: 3,
    );
    final first = (await scheduler.schedule('a')).lease!;
    final a1 = scheduler.schedule('a');
    final a2 = scheduler.schedule('a');
    final b1 = scheduler.schedule('b');
    first.releaseConfirmed();

    (await a1).lease!.releaseConfirmed();
    (await b1).lease!.releaseConfirmed();
    (await a2).lease!.releaseConfirmed();

    expect(scheduler.active, 0);
    expect(scheduler.queued, 0);
  });

  test('queued cancellation denies without consuming a permit', () async {
    final scheduler = PluginInvocationScheduler(maxConcurrent: 1, maxQueued: 2);
    final first = (await scheduler.schedule('a')).lease!;
    final cancellation = PluginCancellationController();
    final pending = scheduler.schedule('b', cancellationToken: cancellation.token);
    cancellation.cancel();

    expect((await pending).denialCode, 'invocation.cancelled');
    expect(scheduler.active, 1);
    expect(scheduler.queued, 0);
    first.releaseConfirmed();
  });

  test('quarantined lease recovers only after confirmed physical exit', () async {
    final scheduler = PluginInvocationScheduler(maxConcurrent: 1, maxQueued: 1);
    final first = (await scheduler.schedule('a')).lease!
      ..quarantine()
      ..quarantine();
    final queued = scheduler.schedule('b');
    var admitted = false;
    unawaited(queued.then((_) => admitted = true));
    await Future<void>.delayed(Duration.zero);

    expect(scheduler.active, 1);
    expect(scheduler.quarantined, 1);
    expect(admitted, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(admitted, isFalse);
    first.releaseConfirmed();
    final second = (await queued).lease!;
    expect(scheduler.quarantined, 0);
    first
      ..releaseConfirmed()
      ..quarantine();
    expect(scheduler.active, 1);
    expect(scheduler.quarantined, 0);
    final third = scheduler.schedule('c');
    expect(scheduler.queued, 1);
    second.releaseConfirmed();
    final thirdLease = (await third).lease!;
    second.releaseConfirmed();
    expect(scheduler.active, 1);
    thirdLease.releaseConfirmed();
    expect(scheduler.active, 0);
  });

  test('unconfirmed physical exit retains its permit and queued work', () async {
    final scheduler = PluginInvocationScheduler(maxConcurrent: 1, maxQueued: 1);
    final retained = (await scheduler.schedule('a')).lease!..quarantine();
    final queued = scheduler.schedule('b');
    var admitted = false;
    unawaited(queued.then((_) => admitted = true));

    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(scheduler.active, 1);
    expect(scheduler.quarantined, 1);
    expect(scheduler.queued, 1);
    expect(admitted, isFalse);

    retained.releaseConfirmed();
    (await queued).lease!.releaseConfirmed();
  });
}
