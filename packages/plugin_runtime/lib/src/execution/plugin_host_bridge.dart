import 'dart:isolate';

import 'package:plugin_runtime/src/execution/plugin_runtime_adapter.dart';

/// Private host operation and log policy shared by same-binary isolates.
abstract final class PluginHostBridgeProtocol {
  /// Exact levels supported by the private logger boundary.
  static const logLevels = {'debug', 'info', 'warn', 'error'};

  /// Checks a log's UTF-8 byte ceiling without allocating an encoded copy.
  static bool isMessageFitsUtf8(String value, int maxBytes) {
    var bytes = 0;
    for (var index = 0; index < value.length; index++) {
      final unit = value.codeUnitAt(index);
      if (unit < 0x80) {
        bytes++;
      } else if (unit < 0x800) {
        bytes += 2;
      } else if (unit >= 0xd800 &&
          unit <= 0xdbff &&
          index + 1 < value.length &&
          value.codeUnitAt(index + 1) >= 0xdc00 &&
          value.codeUnitAt(index + 1) <= 0xdfff) {
        bytes += 4;
        index++;
      } else {
        bytes += 3;
      }
      if (bytes > maxBytes) return false;
    }
    return true;
  }
}

/// Operations authorized by the selected Plugin API profile.
enum PluginHostOperation {
  /// Reads a declared invocation setting.
  settingsGet('settings.get'),

  /// Reads runtime information.
  runtimeInfo('runtime.info'),

  /// Reads one storage key.
  storageGet('storage.get'),

  /// Sets one storage key.
  storageSet('storage.set'),

  /// Removes one storage key.
  storageRemove('storage.remove'),

  /// Checks one storage key.
  storageHas('storage.has'),

  /// Applies an atomic storage batch.
  storageBatch('storage.batch'),

  /// Writes a best-effort diagnostic.
  loggerWrite('logger.write');

  const PluginHostOperation(this.name);

  /// The frozen name used only at the interpreted native API boundary.
  final String name;

  /// Resolves a public native operation without accepting arbitrary host methods.
  static PluginHostOperation? fromName(String name) {
    for (final operation in values) {
      if (operation.name == name) return operation;
    }
    return null;
  }

  /// Whether this operation requires installation-scoped storage.
  bool get isStorage => switch (this) {
    storageGet || storageSet || storageRemove || storageHas || storageBatch => true,
    _ => false,
  };
}

/// A validated storage operation and its bounded JSON payload.
final class PluginStorageCommand {
  /// Retains one storage operation for the installation-bound host session.
  const PluginStorageCommand(this.operation, this.payload);

  /// The authorized storage operation.
  final PluginHostOperation operation;

  /// The bounded, JSON-compatible command arguments.
  final Object? payload;

  /// Rejects malformed storage structure before dispatch, leaving domain limits to persistence.
  bool get hasValidShape {
    if (!operation.isStorage || payload is! Map<Object?, Object?>) return false;
    final args = payload! as Map<Object?, Object?>;
    if (operation == PluginHostOperation.storageBatch) {
      if (args.length != 1 || !args.containsKey('operations')) return false;
      final operations = args['operations'];
      if (operations is! List<Object?> || operations.length > 64) return true;
      for (final item in operations) {
        if (item is! Map<Object?, Object?> ||
            (item['method'] != 'set' && item['method'] != 'remove') ||
            item.keys.any(
              (key) =>
                  key != 'method' && key != 'key' && (item['method'] != 'set' || key != 'value'),
            )) {
          return false;
        }
      }
      return true;
    }
    return args.keys.every(
      (key) => key == 'key' || (operation == PluginHostOperation.storageSet && key == 'value'),
    );
  }
}

/// The immutable sendable start value owned by the supervisor.
final class PluginWorkerStart {
  /// Creates a start value with no adapter or persistence object crossing isolates.
  const PluginWorkerStart({
    required this.supervisorPort,
    required this.workerEntrypoint,
    required this.wireProtocolVersion,
    required this.adapterPayload,
    required this.request,
    required this.deadlineEpochMicroseconds,
    required this.snapshot,
    required this.allowedOperations,
  });

  /// The supervisor event endpoint.
  final SendPort supervisorPort;

  /// The selected runtime's top-level worker entrypoint.
  final PluginWorkerEntrypoint workerEntrypoint;

  /// The selected invocation wire version.
  final int wireProtocolVersion;

  /// A sendable adapter-owned worker payload.
  final Object? adapterPayload;

  /// The bounded frozen-wire invocation request.
  final Object? request;

  /// The absolute admitted worker deadline.
  final int deadlineEpochMicroseconds;

  /// The invocation-time settings and runtime snapshot.
  final Map<String, Object?> snapshot;

  /// The selected profile's allowed native operations.
  final Set<PluginHostOperation> allowedOperations;
}

/// Base type for all private worker-to-supervisor events.
sealed class PluginWorkerEvent {
  /// Carries the invocation identity for supervisor validation.
  const PluginWorkerEvent(this.invocationId);

  /// Invocation that owns this event.
  final String invocationId;
}

/// Binds the one response endpoint before any worker host calls.
final class PluginWorkerReady extends PluginWorkerEvent {
  /// Registers the worker-owned reply port for this invocation.
  const PluginWorkerReady(super.invocationId, this.replyPort);

  /// The only endpoint that may receive this worker's host replies.
  final SendPort replyPort;
}

/// One storage request correlated to the worker's registered response endpoint.
final class PluginWorkerCall extends PluginWorkerEvent {
  /// Creates an isolate-sendable storage request.
  const PluginWorkerCall(super.invocationId, this.callId, this.command);

  /// Unique call identifier within this invocation.
  final int callId;

  /// Requested storage operation and bounded JSON payload.
  final PluginStorageCommand command;
}

/// One best-effort diagnostic entry.
final class PluginWorkerLog extends PluginWorkerEvent {
  /// Creates a bounded log entry.
  const PluginWorkerLog(super.invocationId, this.callId, this.payload);

  /// Unique event identifier within this invocation.
  final int callId;

  /// Bounded JSON log payload.
  final Object? payload;
}

/// Reports a native callback contract violation that must end the invocation.
final class PluginWorkerViolation extends PluginWorkerEvent {
  /// Creates a terminal protocol violation event.
  const PluginWorkerViolation(super.invocationId, [this.code = 'host_call.protocol_invalid']);

  /// Safe failure code for invalid native input.
  final String code;
}

/// Reports best-effort logs dropped by the worker.
final class PluginWorkerDroppedLogs extends PluginWorkerEvent {
  /// Creates a bounded aggregate of rejected log entries.
  const PluginWorkerDroppedLogs(super.invocationId, this.count);

  /// Number of entries dropped.
  final int count;
}

/// Transfers the encoded invocation response as the worker physically exits.
final class PluginWorkerTerminal extends PluginWorkerEvent {
  /// Creates a terminal response with the selected frozen invocation wire.
  const PluginWorkerTerminal(super.invocationId, this.response);

  /// Encoded invocation response.
  final Object? response;
}

/// The supervisor's correlated response to exactly one pending worker call.
final class PluginHostReply {
  /// Creates a sendable bounded host response.
  const PluginHostReply(this.invocationId, this.callId, this.result);

  /// Owning invocation.
  final String invocationId;

  /// Owning call.
  final int callId;

  /// Bounded JSON response.
  final Object? result;
}
