import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/api/plugin_api_adapter.dart';
import 'package:plugin_runtime/src/api/plugin_profile_catalog.dart';
import 'package:plugin_runtime/src/execution/execution.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:shinga_plugin_sdk/native_runtime.dart';

// The optional return observes the actual spawn settlement, never a wrapper
// future or an alternative source of physical-exit confirmation.
typedef _WorkerLauncher =
    void Function(
      PluginWorkerStart message,
      Future<void>? Function() launch,
    );

const _workerSpawnerZoneKey = #pluginRuntimeWorkerSpawner;
const _workerDeadlineZoneKey = #pluginRuntimeWorkerDeadlineEpochMicroseconds;

/// Executes inspected artifacts through one bounded supervised worker lifecycle.
final class PluginRuntimeExecutor {
  /// Creates an executor from the same compiled graph used by inspection.
  const PluginRuntimeExecutor({
    required this.catalog,
    required this.scheduler,
    required this.currentLocale,
    this.hostCapabilities,
  });

  /// The same composition-linked catalog used by inspection.
  final PluginProfileCatalog catalog;

  /// Process-wide fair physical-isolate scheduler.
  final PluginInvocationScheduler scheduler;

  /// Supplies the effective app locale at actual worker start, after admission.
  final LocaleTag Function() currentLocale;

  /// Host-owned installation binding; never supplied by interpreted code.
  final PluginHostCapabilities? hostCapabilities;

  /// Canonicalizes and executes one method through the artifact's exact profile.
  ///
  /// [validateEnvironment] observes actual immutable post-admission values before
  /// spawn and may reject the call without starting a worker. It is synchronous
  /// and must not retain a lease while recursively scheduling schema work.
  /// [awaitSettlement] additionally awaits confirmed worker exit and admitted
  /// host work, for lifecycle owners that must close or retire persistence.
  Future<PluginInvocationResponse> invoke({
    required PluginExecutableArtifact artifact,
    required String invocationId,
    required String method,
    required Object? params,
    required PluginInvocationLimits limits,
    PluginCancellationToken? cancellationToken,
    PluginError? Function(PluginHostSnapshot snapshot)? validateEnvironment,
    bool awaitSettlement = false,
  }) async {
    if (cancellationToken?.isCancelled ?? false) return _cancelledFailure();
    final profile = artifact.profile;
    if (!catalog.owns(profile)) return _engineFailure('adapter.profile_invalid');
    final apiAdapter = profile.apiAdapter;
    final runtimeBridge = profile.runtimeBridge;

    final Object? canonicalParams;
    try {
      canonicalParams = apiAdapter.validateMethodParams(
        method,
        params,
      );
    } on PluginApiValidationException {
      return _protocolFailure('api.params_invalid');
    }
    final CapturedPluginInvocationRequest request;
    try {
      request = CapturedPluginInvocationRequest(
        invocationId: invocationId,
        pluginId: artifact.pluginId,
        pluginVersion: artifact.pluginVersion,
        method: method,
        params: canonicalParams,
        visitModel: visitSourceNativeGraph,
      );
    } on PluginProtocolException {
      return _protocolFailure('invocation.request_invalid');
    }
    final decision = await scheduler.schedule(
      artifact.pluginId,
      cancellationToken: cancellationToken,
    );
    final lease = decision.lease;
    if (lease == null) {
      if (decision.denialCode == 'invocation.cancelled') return _cancelledFailure();
      return PluginInvocationResponse.failure(
        PluginError(
          category: PluginErrorCategory.hostDenied,
          code: decision.denialCode ?? 'scheduler.queue_saturated',
        ),
      );
    }

    final supervisor = _InvocationSupervisor(
      artifact: artifact,
      limits: limits,
      cancellationToken: cancellationToken,
      request: request,
      runtimeBridge: runtimeBridge,
      workerEntrypoint: profile.workerEntrypoint,
      allowedOperations: profile.hostOperations,
      supportedCapabilities: profile.capabilities,
      lease: lease,
      hostCapabilities: hostCapabilities,
      currentLocale: currentLocale,
      validateEnvironment: validateEnvironment,
    );
    final response = await supervisor.run();
    if (awaitSettlement) await supervisor.settled;
    if (!response.isSuccess) return response;
    try {
      final result = apiAdapter.validateMethodResult(request.method, response.result);
      return identical(result, response.result)
          ? response
          : PluginInvocationResponse.success(result);
    } on PluginApiValidationException {
      return _protocolFailure('api.result_invalid');
    }
  }
}

final class _InvocationSupervisor {
  _InvocationSupervisor({
    required this.artifact,
    required this.limits,
    required this.cancellationToken,
    required this.request,
    required this.runtimeBridge,
    required this.workerEntrypoint,
    required this.allowedOperations,
    required this.supportedCapabilities,
    required this.hostCapabilities,
    required this.currentLocale,
    required PluginSchedulerLease lease,
    required this.validateEnvironment,
  }) : _lifetime = _WorkerLifetime(lease);

  final PluginExecutableArtifact artifact;
  final PluginInvocationLimits limits;
  final PluginCancellationToken? cancellationToken;
  final CapturedPluginInvocationRequest request;
  final PluginRuntimeBridge runtimeBridge;
  final PluginWorkerEntrypoint workerEntrypoint;
  final Set<PluginHostOperation> allowedOperations;
  final Set<String> supportedCapabilities;
  final _WorkerLifetime _lifetime;
  final PluginHostCapabilities? hostCapabilities;
  final LocaleTag Function() currentLocale;
  final PluginError? Function(PluginHostSnapshot snapshot)? validateEnvironment;
  final List<Future<void>> _hostWork = [];

  Future<void> get settled async {
    await _lifetime.settled;
    await Future.wait(_hostWork);
  }

  PluginHostSession? _hostSession;
  SendPort? _workerReplyPort;
  final Set<int> _pendingHostCalls = {};
  final Set<int> _seenHostCalls = {};
  var _totalHostCalls = 0;
  var _acceptedLogs = 0;
  var _receivedLogs = 0;
  final Completer<PluginInvocationResponse> _terminal = Completer();
  final ReceivePort _messages = ReceivePort();
  final ReceivePort _errors = ReceivePort();

  final PluginCancellationController _hostCancellation = PluginCancellationController();
  _PreparationContinuation? _preparation;
  final Set<_HostContinuation> _hostContinuations = {};
  StreamSubscription<Object?>? _messageSubscription;
  StreamSubscription<Object?>? _errorSubscription;
  PluginCancellationRegistration? _cancellationRegistration;
  Timer? _hardTimer;
  var _finishing = false;
  late final DateTime _deadline;
  late final int _deadlineEpochMicroseconds;

  Future<PluginInvocationResponse> run() {
    _deadline = DateTime.now().add(limits.hardDeadline);
    _deadlineEpochMicroseconds = _deadline.microsecondsSinceEpoch;
    _messageSubscription = _messages.listen(_handleMessage);
    _errorSubscription = _errors.listen((_) => _claimTerminal(_engineFailure('worker.failure')));
    _cancellationRegistration = cancellationToken?.register(() {
      _claimTerminal(_cancelledFailure());
    });
    if (_finishing) {
      _cancellationRegistration?.unregister();
      return _terminal.future;
    }
    final delay = _deadline.difference(DateTime.now());
    _hardTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () => _claimTerminal(_timeoutFailure('invocation.hard_timeout')),
    );
    final host = hostCapabilities;
    if (host == null) {
      _startWorker();
    } else {
      final continuation = _PreparationContinuation(this);
      _preparation = continuation;
      try {
        final work = host
            .prepare(artifact, _hostCancellation.token)
            .then<void>(
              continuation.complete,
              onError: continuation.reject,
            );
        _hostWork.add(work);
        unawaited(work);
      } on Object catch (error, stack) {
        continuation.reject(error, stack);
      }
    }
    return _terminal.future;
  }

  void _prepared(PluginHostSession? session) {
    _preparation = null;
    if (_finishing) return;
    if (session == null) {
      _claimTerminal(
        PluginInvocationResponse.failure(
          PluginError(category: PluginErrorCategory.hostDenied, code: 'configuration-required'),
        ),
      );
      return;
    }
    _hostSession = session;
    if (!_validateEnvironment(session.snapshot)) return;
    _startWorker();
  }

  bool _validateEnvironment(PluginHostSnapshot snapshot) {
    try {
      final error = validateEnvironment?.call(snapshot);
      if (error == null) return true;
      _claimTerminal(PluginInvocationResponse.failure(error));
    } on Object {
      _claimTerminal(_engineFailure('host.environment_validation_failed'));
    }
    return false;
  }

  void _startWorker() {
    if (_finishing) return;
    if (_deadlineExpired) {
      _claimTerminal(_timeoutFailure('invocation.hard_timeout'));
      return;
    }
    final Object? adapterPayload;
    try {
      adapterPayload = runtimeBridge.createWorkerPayload(artifact);
    } on Object {
      _claimTerminal(_engineFailure('adapter.payload_invalid'));
      return;
    }
    final deadlineOverride = Zone.current[_workerDeadlineZoneKey];
    final snapshot = PluginWorkerEnvironment(
      _hostSession?.snapshot ??
          PluginHostSnapshot(
            settings: const {},
            platform: Platform.operatingSystem,
            locale: currentLocale(),
          ),
      supportedCapabilities,
    );
    if (_hostSession == null && !_validateEnvironment(snapshot.host)) return;
    final message = PluginWorkerStart(
      supervisorPort: _messages.sendPort,
      workerEntrypoint: workerEntrypoint,
      adapterPayload: adapterPayload,
      request: request,
      deadlineEpochMicroseconds: deadlineOverride is int
          ? deadlineOverride
          : _deadlineEpochMicroseconds,
      snapshot: snapshot,
      allowedOperations: allowedOperations,
    );
    _lifetime.launch(
      message,
      _errors.sendPort,
      () => _claimTerminal(_engineFailure('worker.failure')),
    );
  }

  void _handleMessage(Object? message) {
    if (_finishing) return;
    if (_deadlineExpired) {
      _claimTerminal(_timeoutFailure('invocation.hard_timeout'));
      return;
    }
    if (message is! PluginWorkerEvent) {
      _claimTerminal(_protocolFailure('worker.message_invalid'));
      return;
    }
    if (message.invocationId != request.invocationId) {
      _claimTerminal(_protocolFailure('host_call.identity_invalid'));
      return;
    }
    if (message is PluginWorkerReady) {
      if (_workerReplyPort != null) {
        _claimTerminal(_protocolFailure('host_call.protocol_invalid'));
      } else {
        _workerReplyPort = message.replyPort;
      }
      return;
    }
    if (message is PluginWorkerTerminal) {
      _claimTerminal(message.response);
      return;
    }
    if (message is PluginWorkerViolation) {
      _claimTerminal(
        _protocolFailure(
          message.code == 'host_call.payload_invalid'
              ? 'host_call.payload_invalid'
              : 'host_call.protocol_invalid',
        ),
      );
      return;
    }
    if (_workerReplyPort == null) {
      _claimTerminal(_protocolFailure('host_call.protocol_invalid'));
      return;
    }
    if (message is PluginWorkerDroppedLogs) {
      if (message.count <= 0) {
        _claimTerminal(_protocolFailure('host_call.protocol_invalid'));
      } else {
        _hostSession?.dropLogs(message.count);
      }
      return;
    }
    final callId = switch (message) {
      PluginWorkerCall(:final callId) ||
      PluginWorkerHttpCall(:final callId) ||
      PluginWorkerLog(:final callId) => callId,
      _ => 0,
    };
    if (callId <= 0 || !_seenHostCalls.add(callId)) {
      _claimTerminal(_protocolFailure('host_call.protocol_invalid'));
      return;
    }
    if (message is PluginWorkerLog) {
      if (!allowedOperations.contains(PluginHostOperation.loggerWrite) || ++_receivedLogs > 100) {
        _claimTerminal(_protocolFailure('host_call.protocol_invalid'));
        return;
      }
      _handleLog(message.payload, callId);
      return;
    }
    final operation = switch (message) {
      PluginWorkerCall(:final command) => command.operation,
      PluginWorkerHttpCall(:final command) => command.operation,
      _ => null,
    };
    if (operation == null ||
        !allowedOperations.contains(operation) ||
        _pendingHostCalls.length >= PluginRuntimeLimits.maxPendingHostCalls ||
        ++_totalHostCalls > PluginRuntimeLimits.maxHostCalls) {
      _claimTerminal(_protocolFailure('host_call.protocol_invalid'));
      return;
    }
    try {
      if (message is PluginWorkerHttpCall) {
        message.command.requireCallResources(request.invocationId, callId);
      } else {
        PluginHostBridgeProtocol.requireCallResources(
          request.invocationId,
          callId,
          (message as PluginWorkerCall).command,
        );
      }
    } on PluginProtocolException {
      _claimTerminal(_protocolFailure('host_call.payload_invalid'));
      return;
    }
    _pendingHostCalls.add(callId);
    final continuation = _HostContinuation(
      this,
      _hostSession,
      request.invocationId,
      callId,
    );
    _hostContinuations.add(continuation);
    _hostWork.add(continuation.settled);
    if (message is PluginWorkerHttpCall) {
      continuation.dispatchHttp(message.command, _hostCancellation.token);
    } else {
      continuation.dispatch((message as PluginWorkerCall).command, _hostCancellation.token);
    }
  }

  void _hostCompleted(_HostContinuation continuation, Object result) {
    _hostContinuations.remove(continuation);
    _pendingHostCalls.remove(continuation.callId);
    if (_finishing) return;
    if (_deadlineExpired) {
      _claimTerminal(_timeoutFailure('invocation.hard_timeout'));
      return;
    }
    _workerReplyPort!.send(switch (result) {
      PluginStorageOutcome() => PluginHostReply(request.invocationId, continuation.callId, result),
      PluginHttpOutcome() => PluginHttpReply(request.invocationId, continuation.callId, result),
      _ => throw StateError('Invalid host outcome'),
    });
  }

  void _handleLog(PluginHostLog entry, int callId) {
    if (_acceptedLogs >= 100) {
      _hostSession?.dropLogs(1);
      return;
    }
    if (_hostSession?.log(entry, request.invocationId, callId) ?? false) {
      _acceptedLogs++;
    }
  }

  void _claimTerminal(PluginInvocationResponse response) {
    if (_finishing) return;
    _finishing = true;
    if (!response.isSuccess) {
      _hostSession?.capture(response.error!.code, request.invocationId);
    }
    _hardTimer?.cancel();
    _cancellationRegistration?.unregister();
    _hostCancellation.cancel();
    _preparation?.detach();
    _preparation = null;
    for (final continuation in _hostContinuations) {
      continuation.detach();
    }
    _hostContinuations.clear();
    _pendingHostCalls.clear();
    _lifetime.stop();
    _messages.close();
    _errors.close();
    unawaited(_messageSubscription?.cancel());
    unawaited(_errorSubscription?.cancel());
    _messageSubscription = null;
    _errorSubscription = null;
    _hostSession = null;
    _workerReplyPort = null;
    if (!_terminal.isCompleted) _terminal.complete(response);
  }

  bool get _deadlineExpired => !DateTime.now().isBefore(_deadline);
}

final class _PreparationContinuation {
  _PreparationContinuation(this._owner);
  _InvocationSupervisor? _owner;

  void complete(PluginHostSession? session) {
    final owner = _owner;
    _owner = null;
    owner?._prepared(session);
  }

  void reject(Object error, StackTrace stack) {
    final owner = _owner;
    _owner = null;
    owner?._claimTerminal(_engineFailure('host.snapshot_unavailable'));
  }

  void detach() => _owner = null;
}

final class _HostContinuation {
  _HostContinuation(this._owner, this._session, this.invocationId, this.callId);
  _InvocationSupervisor? _owner;
  PluginHostSession? _session;
  final String invocationId;
  final int callId;
  bool _http = false;
  final Completer<void> _settled = Completer<void>();
  Future<void> get settled => _settled.future;

  void dispatchHttp(PluginHttpCommand command, PluginCancellationToken token) {
    _http = true;
    try {
      final session = _session;
      if (command is PluginHttpRejected) {
        completeHttp(PluginHttpFailure(command.error));
      } else if (session == null) {
        completeHttp(const PluginHttpFailure(PluginHttpErrorCode.denied));
      } else {
        unawaited(session.http(command, token).then<void>(completeHttp, onError: reject));
      }
    } on Object catch (error, stack) {
      reject(error, stack);
    }
  }

  void completeHttp(PluginHttpOutcome result) {
    if (!_settled.isCompleted) _settled.complete();
    final owner = _owner;
    _owner = null;
    final session = _session;
    _session = null;
    if (owner == null) return;
    if (result is PluginHttpFailure) session?.capture(result.error.id, invocationId, callId);
    owner._hostCompleted(this, result);
  }

  void dispatch(PluginStorageCommand command, PluginCancellationToken token) {
    try {
      final session = _session;
      if (session == null) {
        complete(const PluginStorageFailure(PluginStorageFailureCode.capabilityDenied));
      } else {
        unawaited(session.call(command, token).then<void>(complete, onError: reject));
      }
    } on Object catch (error, stack) {
      reject(error, stack);
    }
  }

  void complete(PluginStorageOutcome result) {
    if (!_settled.isCompleted) _settled.complete();
    final owner = _owner;
    _owner = null;
    final session = _session;
    _session = null;
    if (owner == null) return;
    try {
      PluginHostBridgeProtocol.requireReplyResources(invocationId, callId, result);
    } on PluginProtocolException {
      owner._claimTerminal(_protocolFailure('host_call.response_invalid'));
      return;
    }
    if (result is PluginStorageFailure) {
      session?.capture(result.error.id, invocationId, callId);
    }
    owner._hostCompleted(this, result);
  }

  void reject(Object error, StackTrace stack) {
    if (_owner == null) {
      if (!_settled.isCompleted) _settled.complete();
      return;
    }
    if (_http) {
      completeHttp(const PluginHttpFailure(PluginHttpErrorCode.transportFailed));
      return;
    }
    _session?.capture('storage.commit_failed', invocationId, callId);
    complete(const PluginStorageFailure(PluginStorageFailureCode.commitFailed));
  }

  void detach() {
    _owner = null;
    _session = null;
  }
}

/// The physical lease survives logical termination only until definitive
/// spawn rejection or observed exit, without retaining an invocation graph.
final class _WorkerLifetime {
  _WorkerLifetime(this._lease) {
    _subscription = _exits.listen((_) => _release());
  }

  final PluginSchedulerLease _lease;
  final Completer<void> _settled = Completer<void>();
  Future<void> get settled => _settled.future;
  final ReceivePort _exits = ReceivePort();
  late final StreamSubscription<Object?> _subscription;
  PluginWorkerStart? _message;
  SendPort? _errorPort;
  void Function()? _failure;
  Isolate? _worker;
  Timer? _quarantineTimer;
  var _started = false;
  var _stopped = false;
  var _released = false;

  void launch(PluginWorkerStart message, SendPort errorPort, void Function() failure) {
    if (_stopped) return;
    _message = message;
    _errorPort = errorPort;
    _failure = failure;
    try {
      final launcher = Zone.current[_workerSpawnerZoneKey];
      if (launcher is _WorkerLauncher) {
        launcher(message, _begin);
      } else {
        unawaited(_begin());
      }
    } on Object {
      final notify = _failure;
      _failure = null;
      if (!_started) _release();
      notify?.call();
    }
  }

  Future<void>? _begin() {
    if (_stopped || _started) return null;
    final message = _message;
    if (message == null) return null;
    _started = true;
    _message = null;
    final errorPort = _errorPort;
    _errorPort = null;
    try {
      return Isolate.spawn<PluginWorkerStart>(
        _runPluginRuntimeWorker,
        message,
        onError: errorPort,
        onExit: _exits.sendPort,
      ).then<void>(_spawned, onError: _rejected);
    } on Object catch (error, stack) {
      _rejected(error, stack);
      return null;
    }
  }

  void _spawned(Isolate worker) {
    if (_released || _stopped) {
      worker.kill(priority: Isolate.immediate);
    } else {
      _worker = worker;
    }
  }

  void _rejected(Object error, StackTrace stack) {
    final notify = _failure;
    _failure = null;
    _release();
    notify?.call();
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _message = null;
    _errorPort = null;
    _failure = null;
    _worker?.kill(priority: Isolate.immediate);
    _worker = null;
    if (!_started) {
      _release();
    } else if (!_released) {
      _quarantineTimer = Timer(PluginRuntimeLimits.terminalCleanupTimeout, () {
        if (!_released) _lease.quarantine();
      });
    }
  }

  void _release() {
    if (_released) return;
    _released = true;
    _quarantineTimer?.cancel();
    _failure = null;
    _message = null;
    _errorPort = null;
    _worker = null;
    _lease.releaseConfirmed();
    _settled.complete();
    _exits.close();
    unawaited(_subscription.cancel());
  }
}

Future<void> _runPluginRuntimeWorker(PluginWorkerStart start) async {
  final supervisorPort = start.supervisorPort;
  PluginInvocationResponse response;
  PluginWorkerContext? context;
  try {
    context = PluginWorkerContext(
      request: start.request,
      deadlineEpochMicroseconds: start.deadlineEpochMicroseconds,
      supervisorPort: supervisorPort,
      allowedOperations: start.allowedOperations,
      snapshot: start.snapshot,
    );
    response = await Future<PluginInvocationResponse>.sync(
      () => start.workerEntrypoint(context!, start.adapterPayload),
    );
    if (response.isSuccess) {
      const BoundedNativeGraph(
        maxBytes: PluginProtocolLimits.maxInvocationOutputBytes,
      ).measure(response.result, visitSourceNativeGraph);
    }
  } on PluginProtocolException {
    response = _protocolFailure('worker.adapter_value_invalid');
  } on Object {
    response = _engineFailure('worker.adapter_failure');
  } finally {
    context?.close();
  }
  final invocationId = context?.request.invocationId ?? start.request.invocationId;
  Isolate.exit(supervisorPort, PluginWorkerTerminal(invocationId, response));
}

PluginInvocationResponse _cancelledFailure() {
  return PluginInvocationResponse.failure(
    PluginError(category: PluginErrorCategory.cancelled, code: 'invocation.cancelled'),
  );
}

PluginInvocationResponse _timeoutFailure(String code) {
  return PluginInvocationResponse.failure(
    PluginError(category: PluginErrorCategory.timeout, code: code),
  );
}

PluginInvocationResponse _engineFailure(String code) {
  return PluginInvocationResponse.failure(
    PluginError(category: PluginErrorCategory.engineFailure, code: code),
  );
}

PluginInvocationResponse _protocolFailure(String code) {
  return PluginInvocationResponse.failure(
    PluginError(category: PluginErrorCategory.protocolViolation, code: code),
  );
}
