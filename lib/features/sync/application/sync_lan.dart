import 'dart:async';
import 'dart:io';

import 'package:shinga/features/sync/application/sync_session.dart';
import 'package:shinga/features/sync/data/discovery.dart';
import 'package:shinga_cloud/shinga_cloud.dart';

/// Owns the current network generation independently of persistent enablement.
final class SyncLan {
  /// Borrows the app session and reports safe invalidations.
  SyncLan(this._session);

  /// Set by the observer while this generation is owned.
  void Function()? onChanged;
  void _changed() => onChanged?.call();
  final SyncSession _session;
  LocalLink? _link;
  SyncDiscovery? _discovery;
  ({GroupInvitation invitation, String? locator})? _offer;
  bool _suspended = false;
  (int?, String?)? _advertising;
  DateTime? _refreshAt;
  final _seen = <(String, int, String?)>{};
  final _labels = <(String, int, String?), NearbyDevice>{};
  (String, int, String?) _key(LocalCandidate candidate) =>
      (candidate.route.address, candidate.route.port, candidate.locator);
  final _dials = <Future<void>>{};
  bool _failed = false;
  bool _joining = false;
  bool _foreground = true;
  ({int port, DateTime deadline})? _completion;

  /// Resume only bilateral completion after a restart, without reopening
  /// invitation discovery or changing the saved sync preference.
  Future<void> restore() async {
    final host = _session.host;
    if (host != null && host.member != null) {
      _completion = await host.completionListener();
      if (_foreground) await host.restorePairing();
    }
  }

  /// Whether this interface can serve the current local invitation or discovery.
  bool get available => _link != null && (_offer == null || _locator != null);

  String? get _locator {
    final direct = _offer?.invitation.direct;
    return direct != null && direct.address == _link?.address && direct.port == _session.host?.port
        ? _offer?.locator
        : null;
  }

  /// Discovery may fail while direct connections remain available.
  bool get failed => _failed;

  /// Public only on the explicit share/display surface.
  String? get link => _offer?.invitation.compact;

  /// Display deadline independent of native advertising state.
  DateTime? get expires =>
      _offer == null ? null : DateTime.fromMillisecondsSinceEpoch(_offer!.invitation.expiry * 1000);

  List<JoinRequest> _requests = const [];
  Future<void>? _reading;

  /// Prompts exist only during the specific offer that produced them.
  List<JoinRequest> get requests =>
      _requests.isNotEmpty &&
          expires?.isAfter(DateTime.now()) == true &&
          _offer?.invitation.group == _session.host?.group
      ? _requests
      : const [];

  /// Never publish a result that crossed withdrawal, replacement or expiry.
  Future<void> pollRequests() => _reading ??= _readRequests().whenComplete(() => _reading = null);

  Future<void> _readRequests() async {
    final invitation = _offer?.invitation;
    if (invitation == null) return;
    final pending = await _session.host!.pending(invitation: invitation);
    if (identical(_offer?.invitation, invitation)) {
      _requests = expires!.isAfter(DateTime.now()) ? pending : const [];
    }
  }

  void _retire() {
    _offer = null;
    _requests = const [];
    _changed();
  }

  /// Current untrusted nearby choices during Join.
  List<NearbyDevice> get nearby {
    final discovery = _discovery;
    if (!_joining || discovery == null || _labels.isEmpty) return const [];
    return List.unmodifiable(discovery.candidates.map((c) => _labels[_key(c)]).nonNulls.toSet());
  }

  /// Called at every dial and accept, including persisted retry routes.
  bool allows(String address) => _foreground && (_link?.allows(address) ?? false);

  /// Whether this generation is permitted to accept new connections.
  bool get foreground => _foreground;

  /// Immediately blocks new sockets, before the next queued drain.
  set foreground(bool value) {
    _foreground = value;
    if (!value) _refreshAt = null;
  }

  /// Rebind on topology changes, retaining the durable preference and any
  /// outstanding application. A stale invitation cannot move to another IP.
  Future<void> reconcile({bool? joining, bool refresh = false}) async {
    if (joining != null) _joining = joining;
    final host = _session.host;
    if (host == null) return;
    final now = DateTime.now();
    final offer = _offer;
    if (offer != null && (host.group != offer.invitation.group || !expires!.isAfter(now))) {
      await _withdraw(host);
    }
    final completion = _completion;
    if (completion != null && (!completion.deadline.isAfter(now) || host.member == null)) {
      // The signed result can have committed since approval, including just
      // before expiry. Only the journal can extend the retrieval deadline.
      _completion = host.member == null ? null : await host.completionListener();
    }
    if (!_foreground) {
      if (!_suspended) await _suspend(host);
      return;
    }
    await host.activate();
    if (_suspended && host.member != null) await host.restorePairing();
    _suspended = false;
    final needed =
        _foreground &&
        (host.enabled || _joining || _offer != null || host.joining || _completion != null);
    final LocalLink? next;
    try {
      next = needed ? await LocalLink.current() : null;
    } on SocketException {
      await _unavailable(host);
      if (!host.hasServer) rethrow;
      return;
    }
    if (!_foreground) {
      await _suspend(host);
      return;
    }
    if (next == null) {
      await _unavailable(host);
      return;
    }
    if (next.address != _link?.address) {
      await _detach(host);
      _link = next;
    }
    if (host.enabled || _offer?.invitation.direct != null || _completion != null) {
      final int port;
      try {
        port =
            host.port ??
            await host.listen(
              next.address,
              _completion?.port ?? _offer?.invitation.direct?.port ?? 43819,
              fallback: true,
            );
      } on TrustFailure catch (reason) {
        if (reason != TrustFailure.disconnected || !host.hasServer) rethrow;
        await _unavailable(host);
        return;
      }
      final old = _offer?.invitation.direct;
      if (old != null &&
          (old.address != next.address || old.port != port) &&
          _offer?.invitation.relay == null) {
        await _withdraw(host);
      }
    }
    _discovery?.expire();
    final locator = _locator;
    final mode = (host.enabled || locator != null ? host.port : null, locator);
    if (!_joining && mode.$1 == null) {
      await _stopDiscovery();
      return;
    }
    if (!refresh && mode == _advertising && _refreshAt?.isAfter(now) == true) return;
    await _stopDiscovery();
    _advertising = mode;
    _refreshAt = now.add(const Duration(seconds: 90));
    _failed = false;
    final discovery = _discovery = SyncDiscovery(next, _resolved, () {
      _failed = true;
      _changed();
    });
    try {
      await discovery.start(port: mode.$1, locator: mode.$2, expiry: _offer?.invitation.expiry);
    } on Exception {
      _failed = true;
      _refreshAt = now.add(const Duration(seconds: 30));
    }
  }

  void _resolved() {
    _changed();
    final host = _session.host;
    final discovery = _discovery;
    if (host == null || discovery == null || !_foreground || host.joining) return;
    if (!host.enabled && (!_joining || host.member != null)) return;
    for (final service in discovery.candidates) {
      if (_dials.length >= 3 || _seen.length >= 32) return;
      final route = service.route;
      if (!host.enabled && service.locator == null ||
          route.address == _link?.address && route.port == host.port ||
          !_seen.add(_key(service))) {
        continue;
      }
      late final Future<void> task;
      task = _visit(host, discovery, service).whenComplete(() {
        _dials.remove(task);
        _onAdmission?.call();
        if (_discovery != null) _resolved();
      });
      _dials.add(task);
    }
  }

  /// Give a fresh browse a bounded admission window before the engine takes
  /// its peer snapshot. A paused or superseded generation cannot finish it.
  Future<void> admit(Future<void> cancelled) async {
    await reconcile(refresh: true);
    final host = _session.host!;
    if ((!available && !host.hasServer) || !_foreground) throw TrustFailure.disconnected;
    final generation = _discovery;
    if (generation == null || failed || host.connected.length >= host.members.length - 1) return;
    final arrived = Completer<void>();
    void check() {
      if (!_foreground ||
          !identical(generation, _discovery) ||
          host.connected.length >= host.members.length - 1) {
        if (!arrived.isCompleted) arrived.complete();
      }
    }

    _onAdmission = check;
    try {
      await Future.any([arrived.future, cancelled])
          .timeout(const Duration(seconds: 5), onTimeout: () {});
    } finally {
      _onAdmission = null;
    }
  }

  void Function()? _onAdmission;

  Future<void> _visit(SyncHost host, SyncDiscovery discovery, LocalCandidate candidate) async {
    try {
      if (host.enabled) {
        await host.rediscover(candidate.route);
      } else {
        final hint = await host.describe(candidate.route, candidate.locator!);
        if (identical(discovery, _discovery)) _labels[_key(candidate)] = hint;
      }
    } on TrustFailure {
      return;
    }
  }

  /// Select only a still-live result from this discovery generation.
  Future<GroupInvitation> select(NearbyDevice candidate) async {
    _discovery?.expire();
    if (!nearby.contains(candidate)) throw TrustFailure.expired;
    return await _session.host!.nearby(candidate);
  }

  /// Open one invitation over the available verified routes.
  Future<void> invite() async {
    final host = _session.host!;
    if (_offer != null) await _withdraw(host);
    if (!_foreground) throw TrustFailure.disconnected;
    LanAddress? direct;
    try {
      final address = _link ??= await LocalLink.current();
      if (address != null) {
        final port = host.port ?? await host.listen(address.address, 43819, fallback: true);
        direct = LanAddress(address.address, port);
      }
    } on SocketException {
      if (!host.hasServer) rethrow;
    } on TrustFailure catch (reason) {
      if (reason != TrustFailure.disconnected || !host.hasServer) rethrow;
    }
    _offer = await host.pairing(direct);
    await reconcile();
  }

  Future<void> _withdraw(SyncHost host) async {
    final old = _offer;
    if (old == null) return;
    _retire();
    // Invalidate immediately, but do not contend with an admitted host read.
    // The polling owner handles its error; withdrawal must still be attempted.
    try {
      await _reading;
    } on Exception {
      // The failed read cannot publish a prompt.
    }
    try {
      await host.cancelInvitation(old.invitation);
    } on TrustFailure catch (reason) {
      if (reason != TrustFailure.stopped) rethrow;
    }
  }

  /// Retain the restricted listener through bilateral completion, even while
  /// automatic exchange is off. No further first-contact advertising is needed.
  Future<void> decide(JoinRequest request, {required bool accept}) async {
    if (!requests.contains(request)) throw TrustFailure.expired;
    await _session.host!.decide(request.request, accept: accept);
    if (!accept) {
      _requests = List.unmodifiable(_requests.where((r) => r.request != request.request));
      await pollRequests();
      return;
    }
    _retire();
    _completion = await _session.host!.completionListener();
    await reconcile();
  }

  /// Stops accepting new requests, not an already approved completion.
  Future<void> withdraw() async {
    final host = _session.host;
    if (host != null) await _withdraw(host);
    await reconcile();
  }

  Future<void> _stopDiscovery() async {
    final old = _discovery;
    _discovery = null;
    _advertising = null;
    _seen.clear();
    _labels.clear();
    try {
      await old?.close();
    } on Exception {
      _failed = true;
    }
  }

  Future<void> _unavailable(SyncHost host) async {
    if (_offer != null && _offer!.invitation.relay == null) await _withdraw(host);
    if (_link != null || host.port != null) await _detach(host);
  }

  Future<void> _detach(SyncHost host) async {
    _link = null;
    await Future.wait([_stopDiscovery(), host.detachLan()]);
    await Future.wait(_dials.toList());
  }

  Future<void> _suspend(SyncHost host) async {
    _link = null;
    await Future.wait([_stopDiscovery(), host.suspend()]);
    _suspended = true;
    await Future.wait(_dials.toList());
  }

  /// Withdraw first contact and drain native actions before host teardown.
  Future<void> close() async {
    final host = _session.host;
    _joining = false;
    _completion = null;
    if (host == null) return;
    try {
      await _withdraw(host);
    } finally {
      await _suspend(host);
    }
  }
}
