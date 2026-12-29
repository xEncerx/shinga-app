import 'dart:io';

import 'package:shinga/features/sync/data/storage/credentials.dart';
import 'package:shinga/features/sync/data/storage/installation.dart';
import 'package:shinga_cloud/shinga_cloud.dart';
import 'package:shinga_library/shinga_library.dart';

/// One app-host lifetime. Caller serializes commands and closes it before the
/// borrowed library. No platform or dependency failure is a fresh installation.
final class SyncSession {
  /// Does not open native credentials or establish network access.
  SyncSession(this._root, this.library);

  final Directory _root;

  /// The app's existing local library.
  final LibraryStore library;
  SyncInstallation? _owner;
  SyncCredentials? _credentials;
  SyncHost? _host;
  GroupInvitation? _attempt;
  bool _lostInstallation = false;
  bool _lostMember = false;

  /// Only available after a custody failure, never for a temporary platform,
  /// transport or ordinary storage error.
  bool get canRecover => _lostInstallation || _lostMember;

  /// Null outside setup or during a blocked reopen.
  SyncHost? get host => _host;

  /// Reopen existing credentials, or provision only on explicit user action.
  Future<void> open(bool Function(String) allows, {bool provision = false}) async {
    final owner = _owner ??= await SyncInstallation.acquire(_root);
    try {
      final credentials = await owner.open(library, provision: provision);
      if (credentials == null) return;
      final endpoint = await credentials.endpoint();
      if (endpoint.empty && !provision) throw TrustFailure.identity;
      _credentials = credentials;
      final host = await SyncHost.open(
        root: owner.operational,
        library: library,
        vault: credentials,
        endpoint: endpoint,
        provision: endpoint.empty,
        allowAddress: allows,
        onLostMember: () => _lostMember = true,
      );
      try {
        if (host.joining) {
          _attempt = await credentials.recover();
        } else {
          await credentials.remember(null);
        }
        _host = host;
      } on Object {
        await host.close();
        rethrow;
      }
    } on UnavailableInstallation {
      _lostInstallation = true;
      rethrow;
    } on TrustFailure catch (reason) {
      _lostInstallation = reason == TrustFailure.identity && !_lostMember;
      rethrow;
    }
  }

  /// Starts one application and saves its exact credentials before transmission.
  Future<Duration?> submit(GroupInvitation invitation, String name, String device) async {
    if (_host!.joining) throw TrustFailure.uncertain;
    if (invitation.expiry <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      throw TrustFailure.expired;
    }
    await _credentials!.remember(invitation);
    _attempt = invitation;
    return await poll(name, device);
  }

  /// Reconciles only the signed attempt recorded by cloud. Display metadata is
  /// ignored by cloud once that attempt exists.
  Future<Duration?> poll(String name, String device) async {
    final attempt = _attempt ?? (throw TrustFailure.uncertain);
    try {
      return await _host!.join(attempt, name: name, device: device);
    } finally {
      await _settle();
    }
  }

  /// Request cancellation, retaining uncertain submissions across restarts.
  Future<void> cancel({bool abandon = false}) async {
    try {
      if (abandon) {
        await _host!.abandonJoin();
      } else {
        await _host!.cancelJoin(_attempt ?? (throw TrustFailure.uncertain));
      }
    } finally {
      await _settle();
    }
  }

  Future<void> _settle() async {
    if (_host!.joining) return;
    await _credentials!.remember(null);
    _attempt = null;
  }

  /// Closes network authority before any confirmed destruction of local trust.
  Future<void> close({bool reset = false}) async {
    final owner = _owner;
    try {
      await _host?.close();
      if (reset) {
        if (owner == null) throw TrustFailure.locked;
        if (_lostMember) {
          await SyncHost.abandonLostMember(
            root: owner.operational,
            library: library,
            vault: _credentials!,
          );
        } else if (_lostInstallation) {
          await owner.reset(library);
        } else {
          throw TrustFailure.unauthorized;
        }
      }
    } finally {
      _host = null;
      _attempt = null;
      _credentials = null;
      _lostInstallation = false;
      _lostMember = false;
      _owner = null;
      await owner?.close();
    }
  }
}
