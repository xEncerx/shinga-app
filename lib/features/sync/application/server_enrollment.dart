import 'package:shinga/features/sync/application/sync_runtime.dart';
import 'package:shinga_cloud/shinga_cloud.dart';

/// One address-entry surface. Private proof state never enters the widget model.
final class ServerEnrollment {
  /// Borrow the active membership for this operation only.
  ServerEnrollment(this._runtime)
    : _session = _runtime.session.host,
      _member = _runtime.session.host?.member;
  final SyncHost? _session;
  final SyncRuntime _runtime;
  final String? _member;
  HostingAttempt? _attempt;
  ({String request, String address})? _pending;
  bool _closed = false;
  bool _ready = false;

  /// Whether local recovery has been checked before accepting new work.
  bool get ready => _ready;

  Future<void> _readPending(SyncHost host) async {
    try {
      _pending = await host.pendingHostingTarget();
      if (recovering) _attempt = null;
      _ready = true;
    } on Exception {
      _ready = false;
      _pending = null;
      _attempt = null;
      rethrow;
    }
  }

  /// Restored destination, including the port used by the saved request.
  String? get savedAddress => _pending?.address;

  /// Prevent queued work from starting after dismissal. A submitted request
  /// remains owned by the host and may still commit.
  void close() => _closed = true;

  /// Display-only identifier for the protected server log.
  String? get request => _pending?.request ?? _attempt?.request;

  /// Whether this action must resume an existing enrollment instead of consuming a code.
  bool get recovering => _pending != null;

  SyncHost get _host {
    final current = _runtime.session.host;
    if (_closed ||
        current == null ||
        !identical(current, _session) ||
        _member == null ||
        current.member != _member ||
        !_runtime.lan.foreground) {
      throw TrustFailure.stopped;
    }
    return current;
  }

  /// Look up interrupted operations without sending anything.
  Future<void> restore() => _runtime.run(() => _readPending(_host));

  /// Start anonymous preflight, without sharing the group or a member key.
  /// A [FormatException] identifies invalid local syntax, not a TLS failure.
  Future<void> begin(String address) => _runtime.run(() async {
    if (!ready || recovering) throw TrustFailure.uncertain;
    final host = _host;
    final HostingAttempt value;
    try {
      value = await HostingAttempt.begin(address);
    } on TrustFailure catch (failure, stack) {
      if ((failure == TrustFailure.invalid || failure == TrustFailure.endpoint) &&
          !HostingAttempt.isValidAddress(address)) {
        Error.throwWithStackTrace(const FormatException(), stack);
      }
      rethrow;
    }
    if (!identical(host, _host)) throw TrustFailure.stopped;
    _attempt = value;
  });

  /// Complete only the matched request; retain uncertain intent through restart.
  Future<void> submit(String? setup) => _runtime.run(() async {
    final host = _host;
    if (_pending case final pending?) {
      await host.resumeHosting(pending.request);
    } else {
      final attempt = _attempt;
      if (attempt == null || setup == null || setup.isEmpty) throw TrustFailure.invalid;
      try {
        await host.addServer(attempt, setup);
      } on Exception {
        await _readPending(host);
        rethrow;
      }
    }
    _pending = null;
    _attempt = null;
  });

  /// Drop an unsubmitted preflight or explicitly abandon only the local retry.
  Future<void> edit() => _runtime.run(() async {
    if (_pending case final pending?) {
      final host = _host;
      await host.forgetHosting(pending.request);
      await _readPending(host);
    }
    _attempt = null;
  });
}
