import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_storage.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';
import 'package:shinga_plugin_sdk/src/source_exceptions.dart';
import 'package:shinga_plugin_sdk/src/source_http.dart';
import 'package:shinga_plugin_sdk/src/source_logger.dart';
import 'package:shinga_plugin_sdk/src/source_models.dart';
import 'package:shinga_plugin_sdk/src/source_runtime_info.dart';
import 'package:shinga_plugin_sdk/src/source_settings.dart';
import 'package:shinga_plugin_sdk/src/source_settings_exception.dart';
import 'package:shinga_plugin_sdk/src/source_storage.dart';
import 'package:shinga_plugin_sdk/src/source_storage_exception.dart';
import 'package:shinga_plugin_sdk/src/storage_operation.dart';

part 'source_context.g.dart';
part 'source_context.native_graph.g.dart';

/// Read-only capabilities inherited by one provider invocation.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
final class SourceContext {
  SourceContext._({
    required this.settings,
    required this.storage,
    required this.http,
    required this.logger,
    required this.runtimeInfo,
  });

  /// The immutable invocation settings.
  final SourceSettings settings;

  /// Installation-scoped persistent storage.
  final SourceStorage storage;

  /// Installation-authorized HTTP with entirely manual cookies.
  final SourceHttp http;

  /// Best-effort, host-redacted logging.
  final SourceLogger logger;

  /// Profile-supported runtime information.
  final SourceRuntimeInfo runtimeInfo;
}

/// Creates an invocation-local context backed by host-authorized operations.
///
/// This host bootstrap function is exported only from `native_runtime.dart`.
SourceContext createNativeSourceContext(Object? Function(String, Object?) hostCall) {
  final runtime = hostCall('runtime.info', null)! as Map<Object?, Object?>;
  return SourceContext._(
    settings: _SnapshotSettings(hostCall),
    storage: _HostStorage(hostCall),
    http: _HostHttp(hostCall, const {}),
    logger: _HostLogger(hostCall),
    runtimeInfo: createNativeSourceRuntimeInfo(
      runtime['platform']! as String,
      LocaleTag.tryParse(runtime['locale']! as String)!,
      (runtime['capabilities']! as List<Object?>).cast<String>().toSet(),
    ),
  );
}

final class _SnapshotSettings implements SourceSettings {
  const _SnapshotSettings(this._hostCall);
  final Object? Function(String, Object?) _hostCall;

  @override
  Future<T?> get<T extends Object>(String id) async => (await _read(id, T)) as T?;

  Future<Object?> _read(String id, Type requestedType) async {
    final requested = requestedType == String
        ? 'String'
        : requestedType == bool
        ? 'bool'
        : requestedType == num
        ? 'num'
        : requestedType == (List<String>)
        ? 'List<String>'
        : 'unsupported';
    final response = _hostCall('settings.get', {'id': id, 'type': requested});
    final data = response! as Map<Object?, Object?>;
    final code = data['code'];
    if (code is String) throw SourceSettingsException(code);
    final value = data['value'];
    return value is List ? List<String>.unmodifiable(value.cast<String>()) : value;
  }
}

/// Reads an invocation snapshot using a host-resolved Dart setting category.
Future<Object?> readNativeSourceSetting(SourceSettings settings, String id, Type requestedType) {
  if (settings is! _SnapshotSettings) {
    throw ArgumentError.value(settings, 'settings', 'must be an invocation snapshot');
  }
  return settings._read(id, requestedType);
}

/// Checks a raw batch before an interpreter bridge copies its outer list.
bool nativeStorageBatchTooLarge(Object? value) =>
    value is List && value.length > PluginStorageLimits.maxBatchOperations;

/// Records a rejected best-effort log without copying its unbounded arguments.
void recordRejectedNativeLog(SourceLogger logger) {
  if (logger is! _HostLogger) throw ArgumentError.value(logger, 'logger');
  logger._hostCall('logger.write', null);
}

final class _HostStorage implements SourceStorage {
  const _HostStorage(this._hostCall);
  final Object? Function(String, Object?) _hostCall;

  Future<Object?> _call(String method, Object? payload) async {
    if (payload is Map && payload['key'] is String) {
      _validateKey(payload['key'] as String);
    }
    final dynamic pending = _hostCall('storage.$method', payload);
    final response = await pending;
    final data = response! as Map<Object?, Object?>;
    final errorCode = data['code'];
    if (errorCode is String) throw SourceStorageException(errorCode);
    return data['value'];
  }

  void _validateValue(Object value) {
    try {
      const BoundedJsonCodec(
        maxBytes: PluginStorageLimits.maxValueBytes,
        hardMaxBytes: PluginProtocolLimits.maxInputBytes,
      ).measure(value);
    } on PluginProtocolException {
      throw const SourceStorageException('storage.invalid_value');
    }
  }

  void _validateKey(String key) {
    if (key.isEmpty || !SourceApiV1Validation.isBoundedText(key, PluginStorageLimits.maxKeyBytes)) {
      throw const SourceStorageException('storage.invalid_key');
    }
  }

  @override
  Future<JsonValue> get(String key) => _call('get', {'key': key});

  @override
  Future<void> set(String key, Object value) async {
    _validateValue(value);
    await _call('set', {'key': key, 'value': value});
  }

  @override
  Future<bool> remove(String key) async => (await _call('remove', {'key': key}))! as bool;

  @override
  Future<bool> has(String key) async => (await _call('has', {'key': key}))! as bool;

  @override
  Future<void> batch(List<StorageOperation> operations) async {
    if (operations.length > PluginStorageLimits.maxBatchOperations) {
      throw const SourceStorageException('storage.invalid_value');
    }
    for (final operation in operations) {
      _validateKey(switch (operation) {
        SetStorageOperation() => operation.key,
        RemoveStorageOperation() => operation.key,
      });
      if (operation is SetStorageOperation) _validateValue(operation.value);
    }
    await _call('batch', {
      'operations': [
        for (final operation in operations)
          switch (operation) {
            SetStorageOperation(:final key, :final value) => {
              'method': 'set',
              'key': key,
              'value': value,
            },
            RemoveStorageOperation(:final key) => {'method': 'remove', 'key': key},
          },
      ],
    });
  }
}

final class _HostHttp implements SourceHttp {
  const _HostHttp(this._hostCall, this.defaults);
  final Object? Function(String, Object?) _hostCall;
  final Map<String, String> defaults;

  @override
  SourceHttp withDefaults({required Map<String, String> headers}) {
    validateSourceHttpGraph([defaults, headers]);
    final merged = <String, String>{};
    for (final layer in [defaults, headers]) {
      for (final entry in layer.entries) {
        merged[entry.key.toLowerCase()] = entry.value;
      }
    }
    return _HostHttp(_hostCall, Map.unmodifiable(merged));
  }

  @override
  Future<SourceHttpResponse> request({
    required String method,
    required Uri url,
    required SourceHttpResponseKind responseKind,
    bool followRedirects = true,
    List<SourceHttpField> query = const [],
    Map<String, String> headers = const {},
    SourceHttpBody? body,
    Duration? timeout,
  }) {
    // Keep ownership capture synchronous even in interpreted author code.
    final payload = SourceHttpCodec.encode(
      method: method,
      url: url,
      responseKind: responseKind,
      followRedirects: followRedirects,
      query: query,
      defaults: defaults,
      headers: headers,
      body: body,
      timeout: timeout,
    );
    return _send(payload, responseKind);
  }

  Future<SourceHttpResponse> _send(
    Map<String, Object?> payload,
    SourceHttpResponseKind responseKind,
  ) async {
    final dynamic pending = _hostCall('http.send', payload);
    final reply = await pending;
    return SourceHttpCodec.decode(reply! as Map<Object?, Object?>, responseKind);
  }
}

final class _HostLogger implements SourceLogger {
  const _HostLogger(this._hostCall);
  final Object? Function(String, Object?) _hostCall;

  void _emit(String level, String message, Map<String, JsonValue>? details) {
    _hostCall('logger.write', {'level': level, 'message': message, 'details': details});
  }

  @override
  void debug(String message, [Map<String, JsonValue>? details]) => _emit('debug', message, details);

  @override
  void info(String message, [Map<String, JsonValue>? details]) => _emit('info', message, details);

  @override
  void warn(String message, [Map<String, JsonValue>? details]) => _emit('warn', message, details);

  @override
  void error(String message, [Map<String, JsonValue>? details]) => _emit('error', message, details);
}

/// Signature metadata generated from the provider declaration.
final class SourceProviderContractMethod {
  /// Creates one generated provider method description.
  const SourceProviderContractMethod(this.returnType, this.parameterTypes, this.isRequired);

  /// Declared asynchronous return type.
  final String returnType;

  /// Declared positional argument types in order.
  final List<String> parameterTypes;

  /// Whether the provider must override the method.
  final bool isRequired;
}

/// Base contract implemented by one plugin entry `SourceProvider`.
@D4rtBridge(libraryUri: 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart')
abstract class SourceProviderBase {
  /// Creates a provider with an inherited read-only invocation context.
  SourceProviderBase();

  /// Capabilities shared by providers running inside this worker invocation.
  SourceContext get context => throw StateError('Provider context requires native dispatch.');

  /// Declares ordered local fields, valid form defaults and local sorts.
  Future<SourceSearchSchema> getSearchSchema();

  /// Searches explicit typed selections and provider-owned pagination state.
  ///
  /// Query-only search must not apply local form or sort defaults. Providers
  /// translate local option IDs themselves and apply every enabled exclusion.
  ///
  /// Use [SearchSchemaValidator] with an explicitly supplied immutable schema;
  /// invocation does not automatically fetch one. Only [SearchSelectionException]
  /// may be mapped to [SourceInvalidRequestException]; invalid declarations remain
  /// author failures. Concrete fields expose typed `read(request)` accessors.
  /// Changing query, values or sort starts a new flow without the old continuation.
  Future<SourceSearchResult> search(SourceSearchRequest request);

  /// Loads complete provider metadata for [id].
  Future<SourceTitleDetails> getTitle(SourceTitleId id);

  /// Loads provider home content when supported.
  Future<SourceHome> getHome() async => throw const SourceUnsupportedException();

  /// Resolves an initial reader URL when supported.
  Future<Uri> getInitialReadUrl(SourceTitleId id) async {
    throw const SourceUnsupportedException();
  }
}
