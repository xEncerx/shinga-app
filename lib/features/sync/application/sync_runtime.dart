import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/widgets.dart';
import 'package:shinga/features/sync/application/sync_lan.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/application/sync_session.dart';
import 'package:shinga_cloud/shinga_cloud.dart';

/// Coordinates the exclusive session, operating-system lifecycle and polling.
/// The application owner serializes all operations through [run].
final class SyncRuntime {
  /// Adopts the supplied session and discovery owner.
  SyncRuntime(this.session, this.lan);

  /// Exclusive cloud and custody lifetime.
  final SyncSession session;

  /// Current platform capability state.
  final SyncLan lan;

  /// Notify the single observing presentation owner.
  void Function()? onChanged;

  /// Reports only expected asynchronous failures to the owning controller.
  void Function(Exception)? onFailure;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  StreamSubscription<void>? _membership;
  StreamSubscription<ExchangeState>? _exchange;
  String? _member;
  DateTime? _lastPass;
  DateTime? _nextPoll;
  DateTime? _networkCheck;
  bool _queued = false;
  bool _closing = false;
  int _admitted = 0;
  Future<void> _tail = Future.value();
  bool _joinScreen = false;

  /// Last local successful receipt, never inferred from an open socket.
  DateTime? get lastPass => _lastPass;

  final _unreachable = <String>{};
  Completer<void>? _refresh;
  Future<void>? _interruption;

  /// Single route and storage sample for the current host generation.
  SyncOutcome get outcome => SyncOutcome.read(session.host, _unreachable);

  void _interruptRefresh() {
    final signal = _refresh;
    if (signal == null || signal.isCompleted) return;
    signal.complete();
    // Refresh does not hold a membership mutation. Fence transfers before
    // waiting for the serialized queue, not after a stalled transfer finishes.
    _interruption = session.host!.suspend().onError<Exception>((error, _) => _failed(error));
  }

  /// Starts lifecycle monitoring; does not wait for secure storage at app startup.
  void start() {
    lan.onChanged = _notify;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.inactive) return;
        lan.foreground =
            state == AppLifecycleState.resumed ||
            Platform.isWindows && state != AppLifecycleState.detached;
        if (!lan.foreground) _interruptRefresh();
        _networkCheck = null;
        _tick();
      },
      onExitRequested: () async {
        await close();
        return AppExitResponse.exit;
      },
    );
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  /// Serializes conflicting host operations. Rejects excess work instead of
  /// retaining an unbounded queue of obsolete commands.
  Future<void> run(Future<void> Function() task) async {
    if (_closing) throw TrustFailure.stopped;
    if (_admitted >= 8) throw TrustFailure.capacity;
    _admitted++;
    final before = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      await before;
      if (_closing) throw TrustFailure.stopped;
      await task();
    } finally {
      _admitted--;
      done.complete();
      _notify();
    }
  }

  void _notify() {
    if (!_closing) onChanged?.call();
  }

  void _failed(Exception error) {
    if (!_closing) onFailure?.call(error);
  }

  /// Restores or explicitly provisions the app host. Lost attempts never become
  /// new requests and always remain available for explicit reconciliation.
  Future<void> open({bool provision = false}) async {
    await session.open(lan.allows, provision: provision);
    final host = session.host;
    if (host == null) return;
    _membership = host.changes.listen((_) {
      _unreachable.removeAll(host.connected);
      _observe();
      _notify();
    });
    _observe();
    await lan.restore();
    await lan.reconcile(joining: _joinScreen);
    if (host.joining) _nextPoll = DateTime.now();
  }

  void _observe() {
    final host = session.host;
    if (host?.member == _member) return;
    _lastPass = null;
    _member = host?.member;
    _unreachable.clear();
    unawaited(_exchange?.cancel());
    _exchange = null;
    if (host == null || host.member == null) return;
    final member = host.member;
    final completed = <String, PeerState>{};
    _exchange = host.watch().listen((exchange) {
      if (_member != member || _closing) return;
      completed.removeWhere((peer, _) => !exchange.peers.containsKey(peer));
      for (final entry in exchange.peers.entries) {
        if (entry.value case PeerState$Progress(finished: true, pending: false)) {
          if (!identical(completed[entry.key], entry.value)) {
            _lastPass = DateTime.now();
            completed[entry.key] = entry.value;
          }
        }
      }
      _notify();
    });
  }

  void _tick() {
    final host = session.host;
    if (_queued || _closing || host == null || !lan.foreground && _networkCheck != null) return;
    if (lan.expires == null && _networkCheck != null) {
      final now = DateTime.now();
      if (_networkCheck!.isAfter(now) &&
          (!host.joining || _nextPoll == null || _nextPoll!.isAfter(now))) {
        return;
      }
    }
    _queued = true;
    unawaited(
      run(() async {
        if (!identical(host, session.host)) return;
        final now = DateTime.now();
        if (_networkCheck?.isAfter(now) != true || lan.expires?.isAfter(now) == false) {
          _networkCheck = now.add(const Duration(seconds: 6));
          await lan.reconcile();
          if (lan.foreground && host.certificateExpiry.difference(now) < const Duration(days: 14)) {
            await host.renew();
          }
        }
        if (!lan.foreground) return;
        if (lan.expires != null) await lan.pollRequests();
        if (host.joining && _nextPoll != null && !_nextPoll!.isAfter(now)) await _poll();
      }).onError<Exception>((error, _) => _failed(error)).whenComplete(() {
        _queued = false;
      }),
    );
  }

  /// Start or stop browsing while the Join route is visible.
  Future<void> browse(bool value) async {
    _joinScreen = value;
    if (value && session.host == null) {
      await open(provision: true);
    } else {
      await lan.reconcile(joining: value);
    }
  }

  /// Begins the exact selected invitation only after the caller confirmed merge.
  Future<void> join(String name, {String? text, NearbyDevice? candidate}) async {
    final invite = candidate == null ? GroupInvitation.scan(text!) : await lan.select(candidate);
    if (!lan.allows(invite.direct.address)) throw TrustFailure.disconnected;
    _nextPoll = null;
    _schedule(await session.submit(invite, name, localDevice));
  }

  void _schedule(Duration? delay) {
    _nextPoll = delay == null ? null : DateTime.now().add(delay);
    if (delay == null) _joinScreen = false;
  }

  Future<void> _poll() async {
    _nextPoll = null;
    _schedule(await session.poll('device', localDevice));
  }

  /// Reconcile an existing attempt without resubmitting a new intent.
  Future<void> retryJoin() async {
    if (_nextPoll == null) await _poll();
  }

  /// Reconnect first, then refresh currently admitted sessions.
  Future<void> refresh({bool full = false}) async {
    final host = session.host!;
    if (!host.enabled) throw TrustFailure.stopped;
    final signal = _refresh = Completer<void>();
    try {
      await lan.admit(signal.future);
      if (signal.isCompleted) return;
      await host.retry(admission: const Duration(seconds: 12));
      if (signal.isCompleted) return;
      final live = host.connected;
      _unreachable
        ..clear()
        ..addAll(host.members.keys.where((id) => id != host.member && !live.contains(id)));
      if (live.isEmpty && _unreachable.isNotEmpty) return;
      await host.refresh(full: full);
    } on Exception {
      if (!signal.isCompleted || lan.foreground && !_closing) rethrow;
    } finally {
      _refresh = null;
      await _interruption;
      _interruption = null;
      if (signal.isCompleted) _networkCheck = null;
    }
  }

  /// Closes dependent resources before custody, preserving the local store.
  Future<void> release({bool reset = false}) async {
    _nextPoll = null;
    _member = null;
    _lastPass = null;
    try {
      await Future.wait<void>([?_membership?.cancel(), ?_exchange?.cancel(), lan.close()]);
    } finally {
      _membership = null;
      _exchange = null;
      await session.close(reset: reset);
    }
  }

  Future<void>? _shutdown;

  /// Fences late work and drains the command owner before releasing the library.
  Future<void> close() => _shutdown ??= _close();
  Future<void> _close() async {
    _closing = true;
    _timer?.cancel();
    _lifecycle?.dispose();
    lan.foreground = false;
    _interruptRefresh();
    await _tail;
    await release();
  }
}
