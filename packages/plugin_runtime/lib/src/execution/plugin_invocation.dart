import 'dart:async';
import 'dart:collection';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/execution/plugin_executable_artifact.dart';

/// Release ceilings enforced by the shared runtime supervisor.
abstract final class PluginRuntimeLimits {
  /// Maximum absolute hard deadline accepted for one invocation.
  static const Duration maxHardDeadline = Duration(seconds: 30);

  /// Maximum running or terminating physical worker isolates.
  static const int maxConcurrency = 8;

  /// Maximum queued invocations process-wide.
  static const int maxQueuedInvocations = 64;

  /// Maximum queued invocations owned by one plugin.
  static const int maxQueuedInvocationsPerPlugin = 8;

  /// Maximum local wait for physical worker exit confirmation.
  static const Duration terminalCleanupTimeout = Duration(milliseconds: 100);
}

/// Validated language-independent limits for one invocation.
final class PluginInvocationLimits {
  /// Creates positive limits that cannot exceed release hard ceilings.
  factory PluginInvocationLimits({
    required Duration hardDeadline,
  }) {
    if (hardDeadline <= Duration.zero || hardDeadline > PluginRuntimeLimits.maxHardDeadline) {
      throw ArgumentError.value(
        hardDeadline,
        'hardDeadline',
        'must be within 1 microsecond and 30 seconds',
      );
    }
    return PluginInvocationLimits._(hardDeadline: hardDeadline);
  }

  PluginInvocationLimits._({required this.hardDeadline});

  /// Absolute supervisor duration after which the worker is killed.
  final Duration hardDeadline;
}

/// A complete immutable request to execute one inspected method.
final class PluginInvocation {
  /// Creates an invocation and verifies the request matches [artifact].
  PluginInvocation({
    required this.artifact,
    required this.request,
    required this.limits,
    this.cancellationToken,
  }) {
    if (request.pluginId != artifact.pluginId ||
        request.pluginVersion != artifact.pluginVersion ||
        request.pluginApiVersion != artifact.pluginApiVersion) {
      throw const PluginProtocolException('invocation.artifact_identity_mismatch');
    }
  }

  /// The exact immutable sources approved by inspection.
  final PluginExecutableArtifact artifact;

  /// The versioned bounded method request.
  final PluginInvocationRequest request;

  /// Mandatory positive execution and child-call limits.
  final PluginInvocationLimits limits;

  /// Optional caller-owned cancellation scope.
  final PluginCancellationToken? cancellationToken;
}

/// A read-only cooperative cancellation signal for an invocation.
final class PluginCancellationToken {
  PluginCancellationToken._(this._completer);

  final Completer<void> _completer;
  final Set<void Function()> _listeners = {};

  /// Whether cancellation has already been requested.
  bool get isCancelled => _completer.isCompleted;

  /// Completes once when cancellation is requested.
  Future<void> get whenCancelled => _completer.future;

  /// Registers a callback that synchronously observes the cancellation claim.
  ///
  /// The callback runs before [PluginCancellationController.cancel] returns so
  /// terminal ownership cannot be overtaken by an already-queued completion.
  /// Every current listener runs in registration order; after notification the
  /// first listener error is rethrown with its original stack trace.
  PluginCancellationRegistration register(void Function() listener) {
    if (isCancelled) {
      listener();
      return PluginCancellationRegistration._(null, null);
    }
    _listeners.add(listener);
    return PluginCancellationRegistration._(this, listener);
  }

  void _notifyListeners() {
    final listeners = _listeners.toList(growable: false);
    _listeners.clear();
    Object? firstError;
    StackTrace? firstStackTrace;
    for (final listener in listeners) {
      try {
        listener();
      } on Object catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }

  void _removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

/// Detaches one synchronous cancellation callback from its token.
final class PluginCancellationRegistration {
  PluginCancellationRegistration._(this._token, this._listener);

  PluginCancellationToken? _token;
  void Function()? _listener;

  /// Stops future notification and releases callback-owned resources.
  void unregister() {
    final listener = _listener;
    if (listener == null) return;
    _token?._removeListener(listener);
    _token = null;
    _listener = null;
  }
}

/// Owns a cancellation token and can cancel it exactly once.
final class PluginCancellationController {
  /// Creates an uncancelled scope.
  PluginCancellationController() : _completer = Completer<void>() {
    token = PluginCancellationToken._(_completer);
  }

  final Completer<void> _completer;

  /// The read-only signal passed to an invocation.
  late final PluginCancellationToken token;

  /// Requests cancellation and ignores repeated requests.
  ///
  /// All listeners are notified synchronously even when one throws. The first
  /// listener error is rethrown only after every listener has observed cancel.
  void cancel() {
    if (_completer.isCompleted) return;
    _completer.complete();
    token._notifyListeners();
  }
}

/// A process-wide bounded fair scheduler for physical plugin isolates.
final class PluginInvocationScheduler {
  /// Creates a scheduler with release-bounded capacity and queues.
  PluginInvocationScheduler({
    int maxConcurrent = PluginRuntimeLimits.maxConcurrency,
    int maxQueued = PluginRuntimeLimits.maxQueuedInvocations,
    int? maxQueuedPerPlugin,
  }) : maxConcurrent = maxConcurrent,
       maxQueued = maxQueued,
       maxQueuedPerPlugin =
           maxQueuedPerPlugin ??
           (maxQueued < PluginRuntimeLimits.maxQueuedInvocationsPerPlugin
               ? maxQueued
               : PluginRuntimeLimits.maxQueuedInvocationsPerPlugin) {
    if (maxConcurrent <= 0 || maxConcurrent > PluginRuntimeLimits.maxConcurrency) {
      throw ArgumentError.value(maxConcurrent, 'maxConcurrent', 'must be within 1..8');
    }
    if (maxQueued <= 0 || maxQueued > PluginRuntimeLimits.maxQueuedInvocations) {
      throw ArgumentError.value(maxQueued, 'maxQueued', 'must be within 1..64');
    }
    if (this.maxQueuedPerPlugin <= 0 ||
        this.maxQueuedPerPlugin > PluginRuntimeLimits.maxQueuedInvocationsPerPlugin ||
        this.maxQueuedPerPlugin > maxQueued) {
      throw ArgumentError.value(
        this.maxQueuedPerPlugin,
        'maxQueuedPerPlugin',
        'must be within 1..8 and no greater than maxQueued',
      );
    }
  }

  /// The configured simultaneous invocation capacity.
  final int maxConcurrent;

  /// Configured process-wide queued capacity.
  final int maxQueued;

  /// Configured queued capacity per plugin.
  final int maxQueuedPerPlugin;

  int _active = 0;
  int _queued = 0;
  int _quarantined = 0;
  final Map<String, Queue<_QueuedInvocation>> _byPlugin = {};
  final Queue<String> _roundRobin = Queue();

  /// The number of currently admitted invocations.
  int get active => _active;

  /// The number of invocations waiting for physical capacity.
  int get queued => _queued;

  /// The number of permits retained after an unconfirmed physical exit.
  int get quarantined => _quarantined;

  /// Admits immediately or enqueues with FIFO and round-robin fairness.
  Future<PluginScheduleDecision> schedule(
    String pluginId, {
    PluginCancellationToken? cancellationToken,
  }) {
    if (cancellationToken?.isCancelled ?? false) {
      return Future.value(const PluginScheduleDecision.denied('invocation.cancelled'));
    }
    if (_active < maxConcurrent && _queued == 0) {
      _active += 1;
      return Future.value(PluginScheduleDecision.admitted(PluginSchedulerLease._(this)));
    }
    final pluginQueue = _byPlugin[pluginId];
    if (_queued >= maxQueued) {
      return Future.value(
        const PluginScheduleDecision.denied('scheduler.queue_saturated'),
      );
    }
    if ((pluginQueue?.length ?? 0) >= maxQueuedPerPlugin) {
      return Future.value(
        const PluginScheduleDecision.denied('scheduler.plugin_queue_saturated'),
      );
    }
    final pending = _QueuedInvocation(this, pluginId, cancellationToken);
    final queue = pluginQueue ?? Queue<_QueuedInvocation>();
    if (pluginQueue == null) {
      _byPlugin[pluginId] = queue;
      _roundRobin.addLast(pluginId);
    }
    queue.addLast(pending);
    _queued += 1;
    pending.listenForCancellation();
    return pending.future;
  }

  /// Cancels every queued invocation owned by [pluginId] before worker spawn.
  int cancelPlugin(String pluginId) {
    final queue = _byPlugin.remove(pluginId);
    if (queue == null) return 0;
    _roundRobin.removeWhere((candidate) => candidate == pluginId);
    final count = queue.length;
    _queued -= count;
    for (final pending in queue) {
      pending.deny('invocation.cancelled');
    }
    return count;
  }

  void _cancel(_QueuedInvocation pending) {
    final queue = _byPlugin[pending.pluginId];
    if (queue == null || !queue.remove(pending)) return;
    _queued -= 1;
    if (queue.isEmpty) {
      _byPlugin.remove(pending.pluginId);
      _roundRobin.removeWhere((candidate) => candidate == pending.pluginId);
    }
    pending.deny('invocation.cancelled');
  }

  void _quarantine() {
    _quarantined += 1;
  }

  void _releaseConfirmed({required bool wasQuarantined}) {
    if (_active > 0) _active -= 1;
    if (wasQuarantined && _quarantined > 0) _quarantined -= 1;
    _drain();
  }

  void _drain() {
    while (_active < maxConcurrent && _roundRobin.isNotEmpty) {
      final pluginId = _roundRobin.removeFirst();
      final queue = _byPlugin[pluginId]!;
      final pending = queue.removeFirst();
      _queued -= 1;
      if (queue.isEmpty) {
        _byPlugin.remove(pluginId);
      } else {
        _roundRobin.addLast(pluginId);
      }
      if (pending.isSettled) continue;
      _active += 1;
      pending.admit(PluginSchedulerLease._(this));
    }
  }
}

/// One immutable scheduler admission result.
final class PluginScheduleDecision {
  /// Creates an admitted result.
  PluginScheduleDecision.admitted(this.lease) : denialCode = null;

  /// Creates a denied or cancelled result.
  const PluginScheduleDecision.denied(this.denialCode) : lease = null;

  /// Physical isolate permit when admitted.
  final PluginSchedulerLease? lease;

  /// Stable reason when no worker may be spawned.
  final String? denialCode;

  /// Whether physical capacity was granted.
  bool get isAdmitted => lease != null;
}

/// An idempotent physical permit settled only after exit confirmation.
final class PluginSchedulerLease {
  PluginSchedulerLease._(this._owner);

  final PluginInvocationScheduler _owner;
  bool _released = false;
  bool _quarantined = false;

  /// Releases reusable capacity after confirmed physical isolate exit.
  void releaseConfirmed() {
    if (_released) return;
    _released = true;
    _owner._releaseConfirmed(wasQuarantined: _quarantined);
  }

  /// Marks this permit unavailable until a later physical exit confirmation.
  void quarantine() {
    if (_released || _quarantined) return;
    _quarantined = true;
    _owner._quarantine();
  }
}

final class _QueuedInvocation {
  _QueuedInvocation(this.owner, this.pluginId, this.cancellationToken);

  final PluginInvocationScheduler owner;
  final String pluginId;
  final PluginCancellationToken? cancellationToken;
  final Completer<PluginScheduleDecision> _completer = Completer();
  PluginCancellationRegistration? _registration;

  Future<PluginScheduleDecision> get future => _completer.future;
  bool get isSettled => _completer.isCompleted;

  void listenForCancellation() {
    _registration = cancellationToken?.register(() => owner._cancel(this));
  }

  void admit(PluginSchedulerLease lease) {
    if (_completer.isCompleted) return;
    _registration?.unregister();
    _completer.complete(PluginScheduleDecision.admitted(lease));
  }

  void deny(String code) {
    if (_completer.isCompleted) return;
    _registration?.unregister();
    _completer.complete(PluginScheduleDecision.denied(code));
  }
}
