import 'dart:async';
import 'dart:isolate';

import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';

/// Language-independent services available inside one plugin worker.
final class PluginWorkerContext {
  /// Creates the context supplied to a registered adapter entrypoint.
  PluginWorkerContext({
    required this.request,
    required this.deadlineEpochMicroseconds,
    required this.supervisorPort,
    required Set<PluginHostOperation> allowedOperations,
    required Map<String, Object?> snapshot,
  }) : allowedOperations = Set.unmodifiable(allowedOperations),
       snapshot = _freezeSnapshot(snapshot) {
    _responses.listen(_onResponse);
    supervisorPort.send(
      PluginWorkerReady(request.invocationId, _responses.sendPort),
    );
  }

  /// The bounded invocation request decoded by the shared worker runtime.
  final PluginInvocationRequest request;

  /// The higher-resolution absolute deadline available to adapter controls.
  final int deadlineEpochMicroseconds;

  /// Supervisor endpoint for private host calls.
  final SendPort supervisorPort;

  /// Only the native operations in this invocation's selected profile.
  final Set<PluginHostOperation> allowedOperations;

  /// Invocation-local, sendable settings and runtime information.
  final Map<String, Object?> snapshot;

  final ReceivePort _responses = ReceivePort();
  final Map<int, Completer<Object?>> _pending = {};
  var _nextCallId = 0;
  var _total = 0;
  var _logsSent = 0;
  var _droppedLogs = 0;
  var _closed = false;

  /// A direct native callback is still subject to supervisor authorization.
  Object? hostCall(String name, Object? payload) {
    if (_closed) return _violation();
    final operation = PluginHostOperation.fromName(name);
    if (operation == null || !allowedOperations.contains(operation)) return _violation();
    if (operation == PluginHostOperation.runtimeInfo) {
      if (payload != null) return _violation();
      return {
        'platform': snapshot['platform'],
        'locale': snapshot['locale'],
        'capabilities': snapshot['capabilities'],
      };
    }
    if (operation == PluginHostOperation.settingsGet) {
      if (payload is! Map<Object?, Object?> ||
          payload.length != 2 ||
          payload['id'] is! String ||
          payload['type'] is! String) {
        return _violation();
      }
      final settings = snapshot['settings']! as Map<Object?, Object?>;
      final types = settings['types']! as Map<Object?, Object?>;
      final id = payload['id']! as String;
      final kind = types[id];
      if (kind == null) return {'code': 'settings.unknown_id'};
      final expected = switch (kind) {
        'text' || 'secret' || 'select' => 'String',
        'boolean' => 'bool',
        'number' => 'num',
        'multiSelect' => 'List<String>',
        _ => null,
      };
      if (expected != payload['type']) return {'code': 'settings.invalid_type'};
      final values = settings['values']! as Map<Object?, Object?>;
      return {'value': values[id]};
    }
    final isLog = operation == PluginHostOperation.loggerWrite;
    if (!isLog && !operation.isStorage) return _violation();
    if (isLog) {
      if (_logsSent >= 100 ||
          payload is! Map<Object?, Object?> ||
          payload.length != 3 ||
          payload['level'] is! String ||
          payload['message'] is! String ||
          !PluginHostBridgeProtocol.logLevels.contains(payload['level']) ||
          !PluginHostBridgeProtocol.isMessageFitsUtf8(payload['message']! as String, 2048)) {
        _droppedLogs++;
        return null;
      }
      try {
        const BoundedJsonCodec(
          maxBytes: 8 * 1024,
          hardMaxBytes: PluginProtocolLimits.maxInputBytes,
        ).measure(payload);
      } on PluginProtocolException {
        _droppedLogs++;
        return null;
      }
      _logsSent++;
    }
    if (!isLog && (_pending.length >= 16 || _total >= 256)) return _violation();
    PluginStorageCommand? command;
    if (!isLog) {
      command = PluginStorageCommand(operation, payload);
      if (!command.hasValidShape) return _violation();
      try {
        const BoundedJsonCodec(
          maxBytes: PluginProtocolLimits.maxInputBytes,
          hardMaxBytes: PluginProtocolLimits.maxInputBytes,
        ).measure(payload);
      } on PluginProtocolException {
        return _violation('host_call.payload_invalid');
      }
    }
    final id = ++_nextCallId;
    final completer = isLog ? null : Completer<Object?>();
    if (completer != null) {
      _pending[id] = completer;
      _total++;
    }
    supervisorPort.send(
      isLog
          ? PluginWorkerLog(request.invocationId, id, payload)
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
    if (_closed ||
        response is! PluginHostReply ||
        response.invocationId != request.invocationId ||
        response.callId <= 0) {
      _sendViolation();
      return;
    }
    final completer = _pending.remove(response.callId);
    if (completer == null) {
      _sendViolation();
      return;
    }
    completer.complete(response.result);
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

Map<String, Object?> _freezeSnapshot(Map<String, Object?> snapshot) => Map.unmodifiable(
  snapshot.map((key, value) => MapEntry(key, _freezeSnapshotValue(value))),
);

Object? _freezeSnapshotValue(Object? value) => switch (value) {
  final Map<Object?, Object?> map => Map<String, Object?>.unmodifiable(
    map.map((key, item) => MapEntry(key! as String, _freezeSnapshotValue(item))),
  ),
  final List<Object?> list => List<Object?>.unmodifiable(list.map(_freezeSnapshotValue)),
  _ => value,
};
