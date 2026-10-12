import 'dart:async';
import 'dart:isolate';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:plugin_runtime/src/execution/plugin_host_snapshot.dart';
import 'package:plugin_runtime/src/execution/plugin_invocation.dart';

/// Language-independent services available inside one plugin worker.
final class PluginWorkerContext {
  /// Creates the context supplied to a registered adapter entrypoint.
  PluginWorkerContext({
    required this.request,
    required this.deadlineEpochMicroseconds,
    required this.supervisorPort,
    required Set<PluginHostOperation> allowedOperations,
    required this.snapshot,
  }) : allowedOperations = Set.unmodifiable(allowedOperations) {
    _responses.listen(_onResponse);
    supervisorPort.send(
      PluginWorkerReady(request.invocationId, _responses.sendPort),
    );
  }

  /// The bounded invocation request admitted by the shared runtime.
  final PluginInvocationRequest request;

  /// The higher-resolution absolute deadline available to adapter controls.
  final int deadlineEpochMicroseconds;

  /// Supervisor endpoint for private host calls.
  final SendPort supervisorPort;

  /// Only the native operations in this invocation's selected profile.
  final Set<PluginHostOperation> allowedOperations;

  /// Owned invocation-local settings and runtime information.
  final PluginWorkerEnvironment snapshot;

  final ReceivePort _responses = ReceivePort();
  final Map<int, Completer<Object?>> _pending = {};
  final Set<int> _httpPending = {};
  var _nextCallId = 0;
  var _total = 0;
  var _logsSent = 0;
  var _droppedLogs = 0;
  var _closed = false;

  /// A direct native callback is still subject to supervisor authorization.
  Object? hostCall(String name, Object? payload) {
    if (_closed) return _violation();
    final operation = PluginHostOperation.fromId(name);
    if (operation == null || !allowedOperations.contains(operation)) return _violation();
    if (operation == PluginHostOperation.runtimeInfo) {
      if (payload != null) return _violation();
      return {
        'platform': snapshot.host.platform,
        'locale': snapshot.host.locale.value,
        'capabilities': snapshot.capabilities.toList(growable: false),
      };
    }
    if (operation == PluginHostOperation.settingsGet) {
      if (payload is! Map<Object?, Object?> || payload.length != 2) return _violation();
      final id = payload['id'];
      if (id is! String) return _violation();
      final requestedType = payload['type'];
      if (requestedType is! String) return _violation();
      final setting = snapshot.host.settings[id];
      if (setting == null) return {'code': 'settings.unknown_id'};
      if (setting.valueKind.requestedType != requestedType) {
        return {'code': 'settings.invalid_type'};
      }
      return {'value': setting.value};
    }
    final isLog = operation == PluginHostOperation.loggerWrite;
    if (!isLog && !operation.isStorage && operation != PluginHostOperation.httpSend) {
      return _violation();
    }
    PluginHostLog? log;
    if (isLog) {
      if (_logsSent >= 100 || (log = PluginHostLog.fromNative(payload)) == null) {
        _droppedLogs++;
        return null;
      }
      _logsSent++;
    }
    if (!isLog &&
        (_pending.length >= PluginRuntimeLimits.maxPendingHostCalls ||
            _total >= PluginRuntimeLimits.maxHostCalls)) {
      return _violation();
    }
    PluginStorageCommand? command;
    PluginHttpCommand? http;
    if (!isLog) {
      try {
        if (operation == PluginHostOperation.httpSend) {
          http = PluginHttpCommand.fromNative(payload);
        } else {
          command = PluginStorageCommand.fromNative(operation, payload);
        }
      } on PluginProtocolException catch (error) {
        return _violation(
          error.code == 'host_call.protocol_invalid'
              ? 'host_call.protocol_invalid'
              : 'host_call.payload_invalid',
        );
      }
    }
    final id = ++_nextCallId;
    final completer = isLog ? null : Completer<Object?>();
    if (completer != null) {
      _pending[id] = completer;
      _total++;
      if (http != null) _httpPending.add(id);
    }
    supervisorPort.send(
      isLog
          ? PluginWorkerLog(request.invocationId, id, log!)
          : http != null
          ? PluginWorkerHttpCall(request.invocationId, id, http)
          : PluginWorkerCall(request.invocationId, id, command!),
    );
    return completer?.future;
  }

  Future<Object?> _violation([String code = 'host_call.protocol_invalid']) {
    _sendViolation(code);
    return Completer<Object?>().future;
  }

  void _sendViolation([String code = 'host_call.protocol_invalid']) {
    supervisorPort.send(PluginWorkerViolation(request.invocationId, code));
  }

  void _onResponse(Object? response) {
    final (identity, id) = switch (response) {
      PluginHostReply(:final invocationId, :final callId) => (invocationId, callId),
      PluginHttpReply(:final invocationId, :final callId) => (invocationId, callId),
      _ => ('', 0),
    };
    if (_closed ||
        identity != request.invocationId ||
        id <= 0 ||
        (_httpPending.contains(id) != (response is PluginHttpReply))) {
      _sendViolation();
      return;
    }
    final completer = _pending.remove(id);
    _httpPending.remove(id);
    if (completer == null) {
      _sendViolation();
      return;
    }
    try {
      completer.complete(switch (response) {
        PluginHttpReply() => response.decode(),
        PluginHostReply(:final result) => switch (result) {
          PluginStorageSuccess(:final value) => {'value': value},
          PluginStorageFailure(:final error) => {'code': error.id},
        },
        _ => throw const PluginProtocolException('host_call.response_invalid'),
      });
    } on Object {
      _sendViolation('host_call.response_invalid');
    }
  }

  /// Sends one bounded aggregate of rejected best-effort log entries.
  void close() {
    if (_droppedLogs > 0) {
      supervisorPort.send(
        PluginWorkerDroppedLogs(request.invocationId, _droppedLogs),
      );
    }
    _closed = true;
    _responses.close();
    _pending.clear();
  }
}
