import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bonsoir/bonsoir.dart';
import 'package:shinga_cloud/shinga_cloud.dart';

/// One routable foreground interface. OS multicast exposure is independent of
/// these filters; DNS-SD contains neither credentials nor a stable identifier.
final class LocalLink {
  LocalLink._(this.address, this._bytes);

  /// Numeric listener address.
  final String address;
  final List<int> _bytes;

  /// Re-evaluates active interfaces after resume and topology changes.
  static Future<LocalLink?> current() async {
    final interfaces = await NetworkInterface.list();
    final choices = <({String name, InternetAddress ip})>[];
    for (final interface in interfaces) {
      final name = interface.name.toLowerCase();
      if (RegExp(r'^(tun\d|tap\d|utun\d|wg\d|ppp\d)|vpn|wireguard|tailscale').hasMatch(name)) {
        return null;
      }
      if (RegExp('^(vethernet|docker|vbox|vmnet|rmnet|dummy|ifb|thread|sit|ip6|gre|tunl)')
          .hasMatch(name)) {
        continue;
      }
      for (final ip in interface.addresses) {
        if (!ip.isLoopback && !ip.isLinkLocal && LanAddress.isLocal(ip)) {
          choices.add((name: name, ip: ip));
        }
      }
    }
    if (choices.isEmpty) return null;
    int rank(({String name, InternetAddress ip}) c) =>
        (c.ip.type == InternetAddressType.IPv4 ? 0 : 2) + (c.name.startsWith('wlan') ? 0 : 1);
    choices.sort((a, b) {
      final order = rank(a).compareTo(rank(b));
      return order != 0 ? order : a.ip.address.compareTo(b.ip.address);
    });
    final chosen = choices.first.ip;
    return LocalLink._(chosen.address, chosen.rawAddress);
  }

  /// Conservative private-subnet policy for incoming, cached and new dials.
  bool allows(String address) {
    final ip = InternetAddress.tryParse(address);
    if (ip == null || !LanAddress.isLocal(ip) || ip.isLoopback || ip.isLinkLocal) return false;
    final bytes = ip.rawAddress;
    if (bytes.length != _bytes.length) return false;
    final prefix = bytes.length == 4 ? 3 : 8;
    for (var i = 0; i < prefix; i++) {
      if (bytes[i] != _bytes[i]) return false;
    }
    return true;
  }
}

/// One ephemeral resolved service. No persistent membership data is broadcast.
typedef LocalCandidate = ({LanAddress route, String? locator, DateTime deadline});

/// A single DNS-SD browse/broadcast generation. Stop before replacing it.
final class SyncDiscovery {
  /// The owner consumes candidate invalidations and decides when to connect.
  SyncDiscovery(this._link, this._changed, this._failure);

  static const _type = '_shinga._tcp';
  final LocalLink _link;
  final void Function() _changed;
  final void Function() _failure;
  final _services = <String, LocalCandidate>{};
  final _resolving = <String>{};
  BonsoirDiscovery? _browse;
  BonsoirBroadcast? _broadcast;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  StreamSubscription<BonsoirBroadcastEvent>? _ads;
  bool _closed = false;
  String? _instance;

  /// Resolved LAN destinations still inside their validity windows.
  Iterable<LocalCandidate> get candidates => _services.values;

  /// Drop stale resolutions even if the native responder lost a goodbye packet.
  void expire() {
    final now = DateTime.now();
    final before = _services.length;
    _services.removeWhere((_, v) => !v.deadline.isAfter(now));
    if (_services.length != before) _changed();
  }

  /// Browses without publishing when [port] is absent. A locator is present
  /// only during an explicit invitation and is not sufficient for admission.
  Future<void> start({int? port, String? locator, int? expiry}) async {
    final browse = _browse = BonsoirDiscovery(type: _type, printLogs: false);
    await browse.initialize();
    _events = browse.eventStream!.listen(_receive, onError: _error);
    await browse.start();
    if (port == null) return;
    final random = Random.secure();
    final name = _instance = 's-${base64Url.encode(List.generate(12, (_) => random.nextInt(256)))}';
    final ad = _broadcast = BonsoirBroadcast(
      printLogs: false,
      service: BonsoirService(
        name: name,
        type: _type,
        port: port,
        attributes: {'v': '1', 'i': ?locator, 'e': ?expiry?.toString()},
      ),
    );
    await ad.initialize();
    _ads = ad.eventStream!.listen((event) {
      if (event is BonsoirBroadcastStoppedEvent || event is BonsoirBroadcastUnknownEvent) {
        _error(event);
      }
    }, onError: _error);
    await ad.start();
  }

  void _error(Object error) {
    if (!_closed) _failure();
  }

  void _receive(BonsoirDiscoveryEvent event) {
    if (_closed) return;
    final service = event.service;
    if (event is BonsoirDiscoveryStoppedEvent || event is BonsoirDiscoveryUnknownEvent) {
      _failure();
      return;
    }
    if (service == null || service.name == _instance) return;
    final name = service.name;
    void forget() {
      _resolving.remove(name);
      if (_services.remove(name) != null) _changed();
    }

    if (event is BonsoirDiscoveryServiceLostEvent ||
        event is BonsoirDiscoveryServiceResolveFailedEvent) {
      forget();
      return;
    }
    if (event is BonsoirDiscoveryServiceFoundEvent && service.hostAddresses.isEmpty) {
      if (_resolving.length < 16 && _resolving.add(name)) unawaited(_resolve(service));
      return;
    }
    _resolving.remove(name);
    if (service.attributes['v'] != '1' ||
        service.port < 1 ||
        service.port > 65535 ||
        (_services.length >= 32 && !_services.containsKey(name))) {
      forget();
      return;
    }
    final ip = service.hostAddresses.where(_link.allows).firstOrNull;
    if (ip == null) {
      forget();
      return;
    }
    final locator = service.attributes['i'];
    final now = DateTime.now();
    var deadline = now.add(const Duration(minutes: 2));
    if (locator != null) {
      final seconds = int.tryParse(service.attributes['e'] ?? '');
      final epoch = now.millisecondsSinceEpoch ~/ 1000;
      if (seconds == null ||
          seconds <= epoch ||
          seconds > epoch + 600 ||
          !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(locator)) {
        forget();
        return;
      }
      deadline = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    }
    _services[name] = (
      route: LanAddress(InternetAddress(ip).address, service.port),
      locator: locator,
      deadline: deadline,
    );
    _changed();
  }

  Future<void> _resolve(BonsoirService service) async {
    try {
      await service.resolve(_browse!.serviceResolver);
    } on Exception {
      _resolving.remove(service.name);
    }
  }

  /// Stops publication and observation, releasing both even on platform error.
  Future<void> close() async {
    _closed = true;
    await Future.wait<void>([
      ?_ads?.cancel(),
      ?_events?.cancel(),
      ?_broadcast?.stop(),
      ?_browse?.stop(),
    ]);
  }
}
