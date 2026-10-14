import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_protocol/plugin_storage.dart';
import 'package:plugin_runtime/src/execution/plugin_host_snapshot.dart';
import 'package:plugin_runtime/src/execution/plugin_runtime_adapter.dart';

part 'package:plugin_runtime/src/execution/plugin_http_bridge.dart';

/// Private host operation and log policy shared by same-binary isolates.
abstract final class PluginHostBridgeProtocol {
  /// The retained conservative call-frame UTF-8 overhead.
  static const int _callFrameBytes = 65;

  /// The retained conservative reply-frame UTF-8 overhead.
  static const int _replyFrameBytes = 52;

  /// Checks a log's UTF-8 byte ceiling without allocating an encoded copy.
  static bool isMessageFitsUtf8(String value, int maxBytes) =>
      utf8Bytes(value, stopAfter: maxBytes) <= maxBytes;

  /// Counts logical UTF-8 bytes without allocating an encoding.
  static int utf8Bytes(String value, {int? stopAfter}) {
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
      if (stopAfter != null && bytes > stopAfter) return bytes;
    }
    return bytes;
  }

  /// Checks immutable command metrics without materializing a control envelope.
  static void requireCallResources(String invocationId, int callId, PluginStorageCommand command) {
    final resource = command._nativeResources;
    final bytes =
        _callFrameBytes +
        _storageJsonBytes(invocationId) +
        _storageJsonBytes(callId) +
        _storageJsonBytes(command.operation.id) +
        resource.serializedBytes;
    if (bytes > PluginProtocolLimits.maxInputBytes ||
        resource.nodes + 5 > PluginProtocolLimits.maxJsonNodes ||
        resource.maxContainerDepth + 1 > PluginProtocolLimits.maxJsonDepth) {
      throw const PluginProtocolException('host_call.payload_invalid');
    }
  }

  /// Applies the original aggregate reply budget to actual owned API data.
  static void requireReplyResources(String invocationId, int callId, PluginStorageOutcome outcome) {
    final base = _replyFrameBytes + _storageJsonBytes(invocationId) + _storageJsonBytes(callId);
    switch (outcome) {
      case PluginStorageSuccess():
        final captured = outcome._captured;
        if (base + 10 + captured.serializedBytes > PluginProtocolLimits.maxOutputBytes ||
            captured.nodes + 5 > PluginProtocolLimits.maxJsonNodes ||
            captured.maxContainerDepth + 2 > PluginProtocolLimits.maxJsonDepth) {
          throw const PluginProtocolException('host_call.response_invalid');
        }
      case PluginStorageFailure():
        if (base + 9 + outcome.error.id.length + 2 > PluginProtocolLimits.maxOutputBytes) {
          throw const PluginProtocolException('host_call.response_invalid');
        }
    }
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

  /// Executes one host-authorized HTTP request.
  httpSend('http.send'),

  /// Writes a best-effort diagnostic.
  loggerWrite('logger.write');

  const PluginHostOperation(this.id);

  /// The frozen interpreted native ID, independent of the Dart enum name.
  final String id;

  /// Resolves a public native operation without accepting arbitrary host methods.
  static PluginHostOperation? fromId(String name) {
    for (final operation in values) {
      if (operation.id == name) return operation;
    }
    return null;
  }

  /// Whether this operation requires installation-scoped storage.
  bool get isStorage => switch (this) {
    storageGet || storageSet || storageRemove || storageHas || storageBatch => true,
    _ => false,
  };
}

typedef _JsonResources = ({int serializedBytes, int nodes, int maxContainerDepth});

/// A storage request whose shape, ownership, and resource metrics are settled.
sealed class PluginStorageCommand {
  const PluginStorageCommand();

  /// Reads one installation-owned key.
  factory PluginStorageCommand.get(String key) => _storageRead(PluginHostOperation.storageGet, key);

  /// Checks whether one installation-owned key exists.
  factory PluginStorageCommand.has(String key) => _storageRead(PluginHostOperation.storageHas, key);

  /// Prepares one immutable encoded value before host admission.
  factory PluginStorageCommand.set(String key, Object value) =>
      _storageWrite(PluginHostOperation.storageSet, [PluginStorageMutation.put(key, value)]);

  /// Removes one installation-owned key.
  factory PluginStorageCommand.remove(String key) =>
      _storageWrite(PluginHostOperation.storageRemove, [PluginStorageMutation.remove(key)]);

  /// Owns an ordered batch without retaining the caller's mutable list.
  factory PluginStorageCommand.batch(List<PluginStorageMutation> mutations) {
    if (mutations.length > PluginStorageLimits.maxBatchOperations) {
      throw ArgumentError('storage.invalid_value');
    }
    return _storageWrite(PluginHostOperation.storageBatch, mutations);
  }

  /// Captures the raw interpreted boundary; malformed structure is terminal.
  ///
  /// Controls are received before one opaque JSON capture; only then are domain
  /// rules checked. Even an oversized batch receives JSON validation before its
  /// catchable count rejection. Unknown methods in an admissible batch are
  /// terminal shape failures, while invalid keys/values are typed rejections.
  static PluginStorageCommand fromNative(PluginHostOperation operation, Object? payload) {
    final controls = _captureStorageControls(operation, payload);
    final captured = const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
    ).capture(controls);
    final resources = (
      serializedBytes: captured.serializedBytes,
      nodes: captured.nodes,
      maxContainerDepth: captured.maxContainerDepth,
    );
    final args = captured.value! as Map<Object?, Object?>;
    PluginStorageRejected reject(PluginStorageFailureCode error) =>
        PluginStorageRejected._(operation, error, resources);
    final batch = operation == PluginHostOperation.storageBatch;
    final rawOperations = batch ? args['operations'] : null;
    if (batch &&
        (rawOperations is! List<Object?> ||
            rawOperations.length > PluginStorageLimits.maxBatchOperations)) {
      return reject(PluginStorageFailureCode.invalidValue);
    }
    if (!batch) {
      final key = args['key'];
      final keyBytes = key is String ? _storageKeyBytes(key) : null;
      if (key is! String || keyBytes == null) {
        return reject(PluginStorageFailureCode.invalidKey);
      }
      if (operation == PluginHostOperation.storageGet ||
          operation == PluginHostOperation.storageHas) {
        return PluginStorageRead._(operation, key, resources);
      }
      final keyJsonBytes = _storageJsonBytes(key);
      if (operation == PluginHostOperation.storageRemove) {
        return PluginStorageWrite._(
          operation,
          UnmodifiableListView([PluginStorageDelete._(key, keyBytes, keyJsonBytes)]),
          resources,
        );
      }
      if (!args.containsKey('value') || args['value'] == null) {
        return reject(PluginStorageFailureCode.invalidValue);
      }
      final put = _nativeStoragePut(
        key,
        keyBytes,
        keyJsonBytes,
        args['value']!,
        resources,
        batch: false,
      );
      if (put == null) return reject(PluginStorageFailureCode.invalidValue);
      return PluginStorageWrite._(operation, UnmodifiableListView([put]), resources);
    }
    final raw = rawOperations! as List<Object?>;
    final length = raw.length;
    final mutations = <PluginStorageMutation>[];
    for (var index = 0; index < length; index++) {
      final item = raw[index]! as Map<Object?, Object?>;
      final key = item['key'];
      final keyBytes = key is String ? _storageKeyBytes(key) : null;
      if (key is! String || keyBytes == null) {
        return reject(PluginStorageFailureCode.invalidKey);
      }
      final keyJsonBytes = _storageJsonBytes(key);
      if (item['method'] == 'remove') {
        mutations.add(PluginStorageDelete._(key, keyBytes, keyJsonBytes));
      } else {
        if (!item.containsKey('value') || item['value'] == null) {
          return reject(PluginStorageFailureCode.invalidValue);
        }
        final itemResources = const BoundedJsonCodec(
          maxBytes: PluginProtocolLimits.maxInputBytes,
          hardMaxBytes: PluginProtocolLimits.maxInputBytes,
        ).measure(item);
        final put = _nativeStoragePut(
          key,
          keyBytes,
          keyJsonBytes,
          item['value']!,
          itemResources,
          batch: true,
        );
        if (put == null) return reject(PluginStorageFailureCode.invalidValue);
        mutations.add(put);
      }
    }
    return PluginStorageWrite._(operation, UnmodifiableListView(mutations), resources);
  }

  /// The authorized native operation.
  PluginHostOperation get operation;
  _JsonResources get _nativeResources;
}

/// A validated get or existence query.
final class PluginStorageRead extends PluginStorageCommand {
  PluginStorageRead._(this.operation, this.key, this._nativeResources);

  @override
  final PluginHostOperation operation;

  /// The captured installation-scoped key.
  final String key;

  @override
  final _JsonResources _nativeResources;
}

/// An immutable ordered write plan; each put is encoded exactly once.
final class PluginStorageWrite extends PluginStorageCommand {
  PluginStorageWrite._(this.operation, this.mutations, this._nativeResources);

  @override
  final PluginHostOperation operation;

  /// Owned mutations in application order.
  final List<PluginStorageMutation> mutations;

  @override
  final _JsonResources _nativeResources;
}

/// A recoverable rejection with no retained raw key or value.
final class PluginStorageRejected extends PluginStorageCommand {
  PluginStorageRejected._(this.operation, this.error, this._nativeResources);

  @override
  final PluginHostOperation operation;

  /// The exact public storage failure.
  final PluginStorageFailureCode error;

  @override
  final _JsonResources _nativeResources;
}

/// A prepared mutation with no control map or mutable value aliases.
sealed class PluginStorageMutation {
  const PluginStorageMutation();

  /// Validates, captures, and encodes one value before asynchronous work.
  factory PluginStorageMutation.put(String key, Object value) {
    final bytes = _storageKeyBytes(key);
    if (bytes == null) throw ArgumentError('storage.invalid_key');
    try {
      final captured = const BoundedJsonCodec(
        maxBytes: PluginStorageLimits.maxValueBytes,
        hardMaxBytes: PluginProtocolLimits.maxInputBytes,
      ).capture(value);
      return PluginStoragePut._(
        key,
        bytes,
        _storageJsonBytes(key),
        jsonEncode(captured.value),
        captured.serializedBytes,
        captured.nodes,
        captured.value is Map || captured.value is List ? captured.maxContainerDepth : -1,
      );
    } on PluginProtocolException {
      throw ArgumentError('storage.invalid_value');
    }
  }

  /// Prepares a deletion without retaining caller containers.
  factory PluginStorageMutation.remove(String key) {
    final bytes = _storageKeyBytes(key);
    if (bytes == null) throw ArgumentError('storage.invalid_key');
    return PluginStorageDelete._(key, bytes, _storageJsonBytes(key));
  }
}

/// One owned encoded put and the byte counts used by quota planning.
final class PluginStoragePut extends PluginStorageMutation {
  const PluginStoragePut._(
    this.key,
    this.keyBytes,
    this._keyJsonBytes,
    this.encodedValue,
    this.valueBytes,
    this._valueNodes,
    this._valueDepth,
  );

  /// The installation-scoped key.
  final String key;

  /// Its logical UTF-8 quota contribution.
  final int keyBytes;

  /// The only retained value representation used for SQL writes.
  final String encodedValue;

  /// Exact serialized UTF-8 bytes captured before encoding.
  final int valueBytes;
  final int _keyJsonBytes;
  final int _valueNodes;
  final int _valueDepth;
}

/// One validated deletion.
final class PluginStorageDelete extends PluginStorageMutation {
  const PluginStorageDelete._(this.key, this.keyBytes, this._keyJsonBytes);

  /// The installation-scoped key.
  final String key;

  /// Its logical UTF-8 quota contribution.
  final int keyBytes;
  final int _keyJsonBytes;
}

/// Recoverable native storage failures with frozen interpreted IDs.
enum PluginStorageFailureCode {
  /// Invalid installation-scoped key.
  invalidKey('storage.invalid_key'),

  /// Invalid JSON value or batch count.
  invalidValue('storage.invalid_value'),

  /// Final installation state exceeds its quota.
  quotaExceeded('storage.quota_exceeded'),

  /// The transaction did not commit.
  commitFailed('storage.commit_failed'),

  /// No capability or cancellation prevented the operation.
  capabilityDenied('capability.denied');

  const PluginStorageFailureCode(this.id);

  /// The public interpreted failure ID.
  final String id;
}

/// A native storage result independent of interpreted control-map framing.
sealed class PluginStorageOutcome {
  const PluginStorageOutcome();
}

/// A successful owned JSON value or nullable void result.
final class PluginStorageSuccess extends PluginStorageOutcome {
  /// Captures actual JSON output once at its ownership boundary.
  PluginStorageSuccess(Object? value)
    : _captured = const BoundedJsonCodec(
        maxBytes: PluginProtocolLimits.maxOutputBytes,
        hardMaxBytes: PluginProtocolLimits.maxOutputBytes,
      ).capture(value);

  final ({Object? value, int serializedBytes, int nodes, int maxContainerDepth}) _captured;

  /// Immutable actual API data, not a native control envelope.
  Object? get value => _captured.value;
}

/// One recoverable typed failure.
final class PluginStorageFailure extends PluginStorageOutcome {
  /// Carries only an exact supported public failure.
  const PluginStorageFailure(this.error);

  /// The authoritative failure identity.
  final PluginStorageFailureCode error;
}

PluginStorageRead _storageRead(PluginHostOperation operation, String key) {
  if (_storageKeyBytes(key) == null) throw ArgumentError('storage.invalid_key');
  return PluginStorageRead._(operation, key, (
    serializedBytes: 8 + _storageJsonBytes(key),
    nodes: 2,
    maxContainerDepth: 0,
  ));
}

PluginStoragePut? _nativeStoragePut(
  String key,
  int keyBytes,
  int keyJsonBytes,
  Object value,
  _JsonResources controls, {
  required bool batch,
}) {
  final valueBytes = controls.serializedBytes - (batch ? 32 : 17) - keyJsonBytes;
  if (valueBytes > PluginStorageLimits.maxValueBytes) return null;
  return PluginStoragePut._(
    key,
    keyBytes,
    keyJsonBytes,
    jsonEncode(value),
    valueBytes,
    controls.nodes - (batch ? 3 : 2),
    controls.maxContainerDepth - 1,
  );
}

int? _storageKeyBytes(String key) {
  if (key.isEmpty || key.length > PluginStorageLimits.maxKeyBytes) return null;
  final bytes = PluginHostBridgeProtocol.utf8Bytes(key);
  return bytes <= PluginStorageLimits.maxKeyBytes ? bytes : null;
}

int _storageJsonBytes(Object? value) => const BoundedJsonCodec(
  maxBytes: PluginProtocolLimits.maxInputBytes,
  hardMaxBytes: PluginProtocolLimits.maxInputBytes,
).serializedBytes(value);

void _checkStorageLength(int actual, int expected) {
  if (actual != expected) throw const PluginProtocolException('host_call.payload_invalid');
}

// Receive closed control fields before any opaque JSON traversal. These short-
// lived views retain cardinality guards while the one JSON capture visits data.
// Their storage is never sent to the supervisor or retained by a command.
_NativeStorageMap _captureStorageControls(PluginHostOperation operation, Object? payload) {
  if (!operation.isStorage || payload is! Map<Object?, Object?>) {
    throw const PluginProtocolException('host_call.protocol_invalid');
  }
  if (operation != PluginHostOperation.storageBatch) {
    return _NativeStorageMap.capture(
      payload,
      operation == PluginHostOperation.storageSet ? const {'key', 'value'} : const {'key'},
    );
  }
  if (payload.length != 1) throw const PluginProtocolException('host_call.protocol_invalid');
  final root = _NativeStorageMap.capture(payload, const {'operations'});
  final operations = root['operations'];
  if (operations is! List<Object?> || operations.length > PluginStorageLimits.maxBatchOperations) {
    return root;
  }
  final length = operations.length;
  final items = <Object?>[];
  for (var index = 0; index < length; index++) {
    _checkStorageLength(operations.length, length);
    final item = operations[index];
    if (item is! Map<Object?, Object?>) {
      throw const PluginProtocolException('host_call.protocol_invalid');
    }
    final itemLength = item.length;
    final method = item['method'];
    if (method is! String || (method != 'set' && method != 'remove')) {
      throw const PluginProtocolException('host_call.protocol_invalid');
    }
    items.add(
      _NativeStorageMap.capture(
        item,
        method == 'set' ? const {'method', 'key', 'value'} : const {'method', 'key'},
        method: method,
        expectedLength: itemLength,
      ),
    );
  }
  _checkStorageLength(operations.length, length);
  root._fields['operations'] = _NativeStorageList(operations, items, length);
  return root;
}

final class _NativeStorageMap extends MapBase<String, Object?> {
  _NativeStorageMap._(this._source, this._fields, this._expectedLength);
  factory _NativeStorageMap.capture(
    Map<Object?, Object?> source,
    Set<String> allowed, {
    String? method,
    int? expectedLength,
  }) {
    final length = expectedLength ?? source.length;
    final fields = <String, Object?>{};
    for (final key in source.keys) {
      _checkStorageLength(source.length, length);
      if (key is! String || !allowed.contains(key)) {
        throw const PluginProtocolException('host_call.protocol_invalid');
      }
      if (fields.containsKey(key)) {
        throw const PluginProtocolException('host_call.payload_invalid');
      }
      fields[key] = null;
    }
    _checkStorageLength(fields.length, length);
    if (method != null && !fields.containsKey('method')) {
      throw const PluginProtocolException('host_call.protocol_invalid');
    }
    for (final key in fields.keys) {
      _checkStorageLength(source.length, length);
      fields[key] = key == 'method' && method != null ? method : source[key];
    }
    _checkStorageLength(source.length, length);
    return _NativeStorageMap._(source, fields, length);
  }
  final Map<Object?, Object?> _source;
  final Map<String, Object?> _fields;
  final int _expectedLength;

  @override
  int get length {
    _checkStorageLength(_source.length, _expectedLength);
    return _fields.length;
  }

  @override
  Iterable<String> get keys => _fields.keys;

  @override
  Object? operator [](Object? key) => _fields[key];

  @override
  void operator []=(String key, Object? value) => throw UnsupportedError('received controls');

  @override
  void clear() => throw UnsupportedError('received controls');

  @override
  Object? remove(Object? key) => throw UnsupportedError('received controls');
}

final class _NativeStorageList extends ListBase<Object?> {
  _NativeStorageList(this._source, this._items, this._expectedLength);

  final List<Object?> _source;
  final List<Object?> _items;
  final int _expectedLength;

  @override
  int get length {
    _checkStorageLength(_source.length, _expectedLength);
    return _items.length;
  }

  @override
  set length(int value) => throw UnsupportedError('received controls');

  @override
  Object? operator [](int index) => _items[index];

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('received controls');
}

PluginStorageWrite _storageWrite(
  PluginHostOperation operation,
  List<PluginStorageMutation> source,
) {
  final length = source.length;
  var bytes = operation == PluginHostOperation.storageBatch ? 17 : 0;
  var nodes = operation == PluginHostOperation.storageBatch ? 2 : 0;
  var depth = operation == PluginHostOperation.storageBatch ? 1 : 0;
  final owned = <PluginStorageMutation>[];
  for (var index = 0; index < length; index++) {
    _checkStorageLength(source.length, length);
    final mutation = source[index];
    owned.add(mutation);
    if (operation == PluginHostOperation.storageBatch && index != 0) bytes++;
    final baseDepth = operation == PluginHostOperation.storageBatch ? 2 : 0;
    switch (mutation) {
      case PluginStoragePut():
        bytes +=
            (operation == PluginHostOperation.storageBatch ? 32 : 17) +
            mutation._keyJsonBytes +
            mutation.valueBytes;
        nodes += (operation == PluginHostOperation.storageBatch ? 3 : 2) + mutation._valueNodes;
        final valueDepth = baseDepth + 1 + mutation._valueDepth;
        if (valueDepth > depth) depth = valueDepth;
      case PluginStorageDelete():
        bytes += (operation == PluginHostOperation.storageBatch ? 26 : 8) + mutation._keyJsonBytes;
        nodes += operation == PluginHostOperation.storageBatch ? 3 : 2;
    }
    if (baseDepth > depth) depth = baseDepth;
  }
  _checkStorageLength(source.length, length);
  return PluginStorageWrite._(
    operation,
    UnmodifiableListView(owned),
    (serializedBytes: bytes, nodes: nodes, maxContainerDepth: depth),
  );
}

/// Exact diagnostic levels at the interpreted logging boundary.
enum PluginHostLogLevel {
  /// Debug diagnostic.
  debug('debug'),

  /// Informational diagnostic.
  info('info'),

  /// Warning diagnostic.
  warn('warn'),

  /// Error diagnostic.
  error('error');

  const PluginHostLogLevel(this.id);

  /// The public interpreted identity.
  final String id;

  /// Resolves only an exact supported identity.
  static PluginHostLogLevel? fromId(String id) {
    for (final level in values) {
      if (level.id == id) return level;
    }
    return null;
  }
}

/// One bounded diagnostic with owned JSON details and no control-map aliases.
final class PluginHostLog {
  PluginHostLog._(this.level, this.message, this.details);

  /// Captures the raw native boundary, returning null for best-effort rejection.
  static PluginHostLog? fromNative(Object? payload) {
    if (payload is! Map<Object?, Object?> || payload.length != 3) return null;
    try {
      final controls = _NativeStorageMap.capture(payload, const {'level', 'message', 'details'});
      final levelId = controls['level'];
      final message = controls['message'];
      if (levelId is! String || message is! String) return null;
      final level = PluginHostLogLevel.fromId(levelId);
      return level == null ? null : _capture(level, message, controls);
    } on PluginProtocolException {
      return null;
    }
  }

  /// Admits host-generated diagnostics through the same bounded value contract.
  ///
  /// The journal can trust the captured controls and still enforce its own
  /// metadata, redaction and final aggregate limits.
  static PluginHostLog? tryCreate({
    required PluginHostLogLevel level,
    required String message,
    Object? details,
  }) => _capture(level, message, {
    'level': level.id,
    'message': message,
    'details': details,
  });

  static PluginHostLog? _capture(
    PluginHostLogLevel level,
    String message,
    Map<Object?, Object?> controls,
  ) {
    if (!PluginHostBridgeProtocol.isMessageFitsUtf8(message, 2048)) return null;
    try {
      final captured =
          const BoundedJsonCodec(
                maxBytes: 8 * 1024,
                hardMaxBytes: PluginProtocolLimits.maxInputBytes,
              ).capture(controls).value!
              as Map<String, Object?>;
      return PluginHostLog._(level, message, captured['details']);
    } on PluginProtocolException {
      return null;
    }
  }

  /// Validated diagnostic severity.
  final PluginHostLogLevel level;

  /// Bounded diagnostic text.
  final String message;

  /// The owned immutable actual JSON data.
  final Object? details;
}

/// Captured start metadata for the supervisor's same-binary isolate boundary.
///
/// The bridge owns its payload and top-level entrypoint; actual isolate spawn
/// enforces sendability. The catalog and persistence composition stay on the host.
final class PluginWorkerStart {
  /// Captures authorization without retaining a caller-owned operation set.
  PluginWorkerStart({
    required this.supervisorPort,
    required this.workerEntrypoint,
    required this.adapterPayload,
    required this.request,
    required this.deadlineEpochMicroseconds,
    required this.snapshot,
    required Set<PluginHostOperation> allowedOperations,
  }) : allowedOperations = Set.unmodifiable(allowedOperations);

  /// The supervisor event endpoint.
  final SendPort supervisorPort;

  /// The selected runtime's top-level worker entrypoint.
  final PluginWorkerEntrypoint workerEntrypoint;

  /// A sendable adapter-owned worker payload.
  final Object? adapterPayload;

  /// The checked immutable same-binary invocation request.
  final CapturedPluginInvocationRequest request;

  /// The absolute admitted worker deadline.
  final int deadlineEpochMicroseconds;

  /// The owned invocation settings and selected profile environment.
  final PluginWorkerEnvironment snapshot;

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

/// One HTTP request sharing storage's call correlation and admission quota.
final class PluginWorkerHttpCall extends PluginWorkerEvent {
  /// Creates an isolate-sendable owned HTTP request.
  const PluginWorkerHttpCall(super.invocationId, this.callId, this.command);

  /// Unique call identifier within this invocation.
  final int callId;

  /// Owned HTTP request without plugin-supplied authority.
  final PluginHttpCommand command;
}

/// One best-effort diagnostic entry.
final class PluginWorkerLog extends PluginWorkerEvent {
  /// Creates a bounded log entry.
  const PluginWorkerLog(super.invocationId, this.callId, this.payload);

  /// Unique event identifier within this invocation.
  final int callId;

  /// The owned typed diagnostic.
  final PluginHostLog payload;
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

/// Transfers the typed terminal outcome as the worker physically exits.
final class PluginWorkerTerminal extends PluginWorkerEvent {
  /// Creates a sendable immutable invocation outcome.
  const PluginWorkerTerminal(super.invocationId, this.response);

  /// The bounded terminal outcome.
  final PluginInvocationResponse response;
}

/// The supervisor's correlated response to exactly one pending worker call.
final class PluginHostReply {
  /// Creates a sendable bounded host response.
  const PluginHostReply(this.invocationId, this.callId, this.result);

  /// Owning invocation.
  final String invocationId;

  /// Owning call.
  final int callId;

  /// The typed outcome owned by the host.
  final PluginStorageOutcome result;
}
