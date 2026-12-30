import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/sync/application/server_enrollment.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/application/sync_runtime.dart';
import 'package:shinga_cloud/shinga_cloud.dart';
import 'package:shinga_library/shinga_library.dart';

part 'sync_state.dart';

/// App-scope owner of the reactive dashboard, independent of the current route.
final class SyncCubit extends Cubit<SyncState> {
  /// Takes ownership of [runtime]; startup failure never prevents library use.
  SyncCubit(SyncRuntime runtime) : _runtime = runtime, super(const SyncState._()) {
    runtime
      ..onChanged = _publish
      ..onFailure = _failure
      ..start();
    unawaited(_command(_open, operation: SyncOperation.opening));
  }

  final SyncRuntime _runtime;
  SyncHost get _host => _runtime.session.host ?? (throw TrustFailure.stopped);
  LibraryStore get _store => _runtime.session.library;
  StreamSubscription<Object?>? _conflicts;
  StreamSubscription<Object?>? _issues;
  static const _pageSize = 24;
  int _offset = 0;
  String? _locale;
  SyncOperation? _operation;
  bool _blocked = false;
  bool _closing = false;
  SyncProblem? _problem;
  String? _lastMember;
  bool _leaving = false;

  /// Only read on the explicit share/display surface.
  String? get invitation =>
      !state.blocked &&
          state.member != null &&
          _runtime.lan.expires?.isAfter(DateTime.now()) == true
      ? _runtime.lan.link
      : null;

  /// Opens independent library projections even when credentials are locked.
  void localize(String locale) {
    if (_locale == locale) return;
    _locale = locale;
    unawaited(_conflicts?.cancel());
    _conflicts = _store.watchConflicts(locale, limit: 1).listen((page) {
      _publish(conflicts: page.total);
    }, onError: _failure);
    _watchIssues();
  }

  void _watchIssues() {
    unawaited(_issues?.cancel());
    _issues = _store.watchIssues(_locale!, limit: _pageSize, offset: _offset).listen((page) {
      if (_offset > 0 && _offset >= page.total) {
        _offset = page.total == 0 ? 0 : ((page.total - 1) ~/ _pageSize) * _pageSize;
        _watchIssues();
        return;
      }
      _publish(issues: page);
    }, onError: _failure);
  }

  /// Observe just the requested window, including subsequent live repairs.
  void issuePage({required bool next}) {
    final target = state.issueOffset + (next ? _pageSize : -_pageSize);
    if (target < 0 || target >= state.issueCount || target == _offset) return;
    _offset = target;
    _watchIssues();
  }

  void _failure(Object error) {
    if (_closing) return;
    _problem = SyncProblem.from(error);
    _publish();
  }

  void _publish({
    int? conflicts,
    ({List<LibraryIssue> rows, int total})? issues,
  }) {
    if (_closing) return;
    final host = _runtime.session.host;
    final member = host?.member;
    if (_lastMember != null && member == null && !_leaving && host != null && !_blocked) {
      _problem = SyncProblem.excluded;
    }
    _lastMember = member;
    final outcome = _runtime.outcome;
    if (_problem == SyncProblem.offline &&
        outcome.devices.any((d) => d.connected) &&
        host?.joining != true) {
      _problem = null;
    }
    final blocked = _blocked || host?.requiresReopen == true || host?.leaving == true;
    final lan = _runtime.lan;
    emit(
      SyncState._(
        operation: _operation,
        blocked: blocked,
        canRecover: _runtime.session.canRecover,
        problem:
            outcome.storage ?? _problem ?? (blocked && !_leaving ? SyncProblem.interrupted : null),
        member: member,
        enabled: host?.enabled ?? false,
        joining: host?.joining ?? false,
        online: lan.available,
        discoveryFailed: lan.failed,
        expires: lan.expires,
        lastPass: host?.lastExchange,
        devices: outcome.devices,
        nearby: lan.nearby,
        requests: lan.requests,
        progress: outcome.awaitingConfirmation,
        conflicts: conflicts ?? state.conflicts,
        issues: issues?.rows ?? state.issues,
        issueCount: issues?.total ?? state.issueCount,
        issueOffset: issues == null ? state.issueOffset : _offset,
      ),
    );
  }

  Future<void> _open({bool provision = false}) async {
    try {
      await _runtime.open(provision: provision);
      _blocked = false;
    } on Exception {
      _blocked = true;
      rethrow;
    }
  }

  // Return transient failures to the initiating interaction. Only session
  // commands can change persistent recovery, never a local library edit.
  Future<SyncProblem?> _command(
    Future<void> Function() task, {
    SyncOperation operation = SyncOperation.updating,
    bool cleanup = false,
  }) async {
    if (_closing || _operation != null && !cleanup) return null;
    if (!cleanup) {
      _operation = operation;
      _publish();
    }
    final previous = _problem;
    final membership = (state.member, state.joining, state.blocked);
    try {
      await _runtime.run(task);
      if (!cleanup &&
          operation != SyncOperation.repairing &&
          _problem == previous &&
          (operation == SyncOperation.retrying ||
              operation == SyncOperation.disabling ||
              operation == SyncOperation.enabling ||
              membership != (state.member, state.joining, state.blocked))) {
        _problem = null;
      }
    } on Exception catch (error) {
      if (error == TrustFailure.cancelled) return null;
      final problem = SyncProblem.from(error);
      if (operation == SyncOperation.repairing) return problem;
      if (cleanup) {
        _problem ??= problem;
      } else if (_blocked ||
          state.blocked ||
          state.joining ||
          operation == SyncOperation.retrying && previous != null) {
        _problem = problem;
      } else {
        return problem;
      }
    } finally {
      if (!cleanup) _operation = null;
      _publish();
    }
    return null;
  }

  /// Creates a disabled group with a fresh member identity.
  Future<SyncProblem?> create(String name) => _command(() async {
    if (_runtime.session.host == null) await _open(provision: true);
    await _host.create(name);
  }, operation: SyncOperation.creating);

  /// Own nearby observation for the visible Join route only.
  Future<SyncProblem?> browse(bool value) => _command(() async {
    if (value && _runtime.session.host == null) await _open(provision: true);
    await _runtime.browse(value);
  }, cleanup: !value);

  /// Local disclosure snapshot; cancellation before [join] has no network effect.
  Future<({int titles, bool deletions})> impact() => _store.mergeImpact();

  /// Submit a verified link or an explicitly selected nearby result.
  Future<SyncProblem?> join(
    String name, {
    String? text,
    NearbyDevice? candidate,
    bool pasted = false,
  }) => _command(() => _runtime.join(name, text: text, candidate: candidate, pasted: pasted));

  /// Reconcile cancellation or explicitly abandon an uncertain request.
  Future<SyncProblem?> cancel({bool abandon = false}) =>
      _command(() => _runtime.session.cancel(abandon: abandon));

  /// Scope server approval to the membership visible when the surface opened.
  ServerEnrollment serverEnrollment() => ServerEnrollment(_runtime);

  /// Issue a five-minute invitation.
  Future<SyncProblem?> invite() => _command(_runtime.lan.invite, operation: SyncOperation.inviting);

  /// Stop advertising on route exit even when a command is pending.
  Future<void> withdraw() => _command(_runtime.lan.withdraw, cleanup: true);

  /// Decide a specific signed prompt.
  Future<SyncProblem?> decide(JoinRequest request, {required bool accept}) =>
      _command(() => _runtime.lan.decide(request, accept: accept));

  /// Changes only the durable exchange preference, not membership.
  Future<SyncProblem?> enable(bool enabled) => _command(() async {
    if (enabled) {
      await _host.resume();
    } else {
      await _host.pause();
    }
    await _runtime.lan.reconcile();
  }, operation: enabled ? SyncOperation.enabling : SyncOperation.disabling);

  /// Publish this device's signed name.
  Future<SyncProblem?> rename(String name) => _command(() => _host.rename(name));

  /// Irreversibly remove this exact member.
  Future<SyncProblem?> remove(String peer) => _command(() => _host.remove(peer));

  /// Leave locally without discarding published library history.
  Future<SyncProblem?> leave() => _command(() async {
    _leaving = true;
    try {
      await _host.leave();
      await _runtime.lan.reconcile();
    } finally {
      _leaving = false;
    }
  });

  /// Retry the blocked capability, never changing the preference.
  Future<SyncProblem?> retry({bool full = false}) => _command(() async {
    if (state.blocked) {
      await _runtime.release();
      await _open();
    } else if (state.joining) {
      await _runtime.retryJoin();
    } else if (state.enabled) {
      await _runtime.refresh(full: full);
    } else {
      await _runtime.lan.reconcile(refresh: true);
    }
  }, operation: SyncOperation.retrying);

  /// Explicitly fenced recovery, not an ordinary leave or remote revocation.
  Future<SyncProblem?> reset() => _command(() async {
    if (!state.blocked || !state.canRecover) throw TrustFailure.unauthorized;
    await _runtime.release(reset: true);
    await _open();
  });

  /// Guarded edit of the still-damaged cover; null restores the source cover.
  Future<SyncProblem?> repair(LibraryIssue issue, PreparedCover? replacement) => _command(() async {
    await _store.repairCover(issue, replacement: replacement);
  }, operation: SyncOperation.repairing);

  @override
  Future<void> close() async {
    _closing = true;
    try {
      await Future.wait<void>([?_conflicts?.cancel(), ?_issues?.cancel(), _runtime.close()]);
    } finally {
      await super.close();
    }
  }
}
