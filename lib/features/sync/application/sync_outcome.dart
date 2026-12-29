import 'dart:io';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:drift/isolate.dart';
import 'package:flutter/services.dart';
import 'package:shinga/features/sync/data/storage/installation.dart';
import 'package:shinga_cloud/shinga_cloud.dart';
import 'package:shinga_library/shinga_library.dart';
import 'package:sqlite3/sqlite3.dart';

/// Stable recovery categories. Never retain a native error or enrollment payload.
enum SyncProblem {
  /// Protected storage is temporarily unavailable.
  locked,

  /// A prior installation could not be authenticated.
  lost,

  /// Active membership ended remotely.
  excluded,

  /// Peer authentication failed.
  trust,

  /// Invalid caller input.
  invalid,

  /// A new invitation is required.
  expired,

  /// Approval was declined.
  rejected,

  /// Reconcile the original request.
  uncertain,

  /// No working route.
  offline,

  /// Unsupported protocol version.
  incompatible,

  /// Receiving needs more storage.
  full,

  /// A storage operation failed.
  storage,

  /// The selected revision changed.
  stale,

  /// Excessive clock difference.
  clock,

  /// A safe retry is needed.
  interrupted;

  /// Routine absence and retry pressure are not recovery actions. A temporary
  /// route failure must not hide a prior exchange failure needing correction.
  static SyncProblem? forPeer(TrustFailure? route, PeerState? exchange) {
    if (route != null &&
        route != TrustFailure.disconnected &&
        route != TrustFailure.capacity &&
        route != TrustFailure.stopped) {
      return from(route);
    }
    if (exchange is! PeerState$Failed) return null;
    return switch (exchange.reason) {
      ExchangeFailure.stopped ||
      ExchangeFailure.disconnected ||
      ExchangeFailure.timeout ||
      ExchangeFailure.busy ||
      ExchangeFailure.changed => exchange.releaseFailure == null ? null : interrupted,
      final reason => from(reason),
    };
  }

  /// Classify storage, protocol and native failures at the host boundary.
  static SyncProblem from(Object failure) {
    var error = failure;
    while (error is DriftRemoteException) {
      error = error.remoteCause;
    }
    return switch (error) {
      UnavailableInstallation() || TrustFailure.identity => lost,
      TrustFailure.locked ||
      PlatformException() ||
      BiometricStorageException() ||
      SqliteException(resultCode: 5 || 6) => locked,
      TrustFailure.excluded => excluded,
      TrustFailure.endpoint || TrustFailure.unauthorized || ExchangeFailure.unauthorized => trust,
      TrustFailure.invalid || FormatException() => invalid,
      TrustFailure.expired => expired,
      TrustFailure.rejected => rejected,
      TrustFailure.uncertain => uncertain,
      TrustFailure.disconnected ||
      SocketException() ||
      ExchangeFailure.disconnected ||
      ExchangeFailure.timeout => offline,
      TrustFailure.incompatible || ExchangeFailure.incompatible => incompatible,
      ExchangeFailure.exhausted ||
      LibraryStorageFailure(exhausted: true) ||
      SqliteException(resultCode: 13) ||
      FileSystemException(osError: OSError(errorCode: 28 || 112)) => full,
      WriteFailure.stale => stale,
      ExchangeFailure.clock => clock,
      TrustFailure.storage ||
      ExchangeFailure.storage ||
      SqliteException() ||
      FileSystemException() ||
      LibraryStorageFailure() => storage,
      _ => interrupted,
    };
  }
}

/// Authenticated membership, independent of temporary DNS-SD observations.
typedef SyncDevice = ({
  String id,
  String name,
  String? type,
  bool connected,
  DateTime? contact,
  SyncProblem? problem,
});

/// Display-only hint used both locally and in applications for membership.
String get localDevice => Platform.isAndroid
    ? 'android'
    : Platform.isWindows
    ? 'desktop'
    : 'unknown';

/// One consistent sample of the host's route and receiving capabilities.
final class SyncOutcome {
  /// Combines the two lifetimes without treating a socket as a finished pass.
  factory SyncOutcome.read(SyncHost? host) {
    if (host == null) return const SyncOutcome._([], false, null);
    final exchange = host.state;
    final connected = host.connected;
    final contacts = host.contacts;
    final failures = host.routeFailures;
    final devices = <SyncDevice>[];
    var work = false;
    for (final entry in host.members.entries) {
      final peer = exchange?.peers[entry.key];
      final live = connected.contains(entry.key);
      if (live && (peer is! PeerState$Progress || !peer.confirmed)) work = true;
      devices.add((
        id: entry.key,
        name: entry.value,
        type: entry.key == host.member ? localDevice : host.device(entry.key),
        connected: live,
        contact: contacts[entry.key],
        problem: host.enabled ? SyncProblem.forPeer(failures[entry.key], peer) : null,
      ));
    }
    final fault = exchange?.storeFailure;
    return SyncOutcome._(
      List.unmodifiable(devices),
      work,
      fault == null ? null : SyncProblem.from(fault),
    );
  }

  const SyncOutcome._(this.devices, this.awaitingConfirmation, this.storage);

  /// Current membership with independent peer failures.
  final List<SyncDevice> devices;

  /// A connected peer still lacks confirmation in one or both directions.
  final bool awaitingConfirmation;

  /// Store-wide failure independent of individual routes.
  final SyncProblem? storage;
}
