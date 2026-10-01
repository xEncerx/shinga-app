import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_values.dart';
import 'package:shinga_plugin_sdk/src/source_exceptions.dart';
import 'package:shinga_plugin_sdk/src/source_logger.dart';
import 'package:shinga_plugin_sdk/src/source_models.dart';
import 'package:shinga_plugin_sdk/src/source_runtime_info.dart';
import 'package:shinga_plugin_sdk/src/source_settings.dart';
import 'package:shinga_plugin_sdk/src/source_settings_exception.dart';
import 'package:shinga_plugin_sdk/src/source_storage.dart';
import 'package:shinga_plugin_sdk/src/source_storage_exception.dart';
import 'package:shinga_plugin_sdk/src/storage_operation.dart';

// The interpreter registers this function; its name is not an authorization boundary.
external Object? __shingaHost(String operation, Object? payload);

/// Read-only capabilities inherited by one provider invocation.
final class SourceContext {
  SourceContext._(Map<Object?, Object?> runtime)
    : settings = const _SnapshotSettings(),
      storage = const _HostStorage(),
      logger = const _HostLogger(),
      runtimeInfo = SourceRuntimeInfo(
        runtime['platform']! as String,
        LocaleTag.tryParse(runtime['locale']! as String)!,
        (runtime['capabilities']! as List<Object?>).cast<String>().toSet(),
      );

  /// The immutable invocation settings.
  final SourceSettings settings;

  /// Installation-scoped persistent storage.
  final SourceStorage storage;

  /// Best-effort, host-redacted logging.
  final SourceLogger logger;

  /// Profile-supported runtime information.
  final SourceRuntimeInfo runtimeInfo;
}

SourceContext? _invocationContext;

SourceContext _sourceContext() => _invocationContext ??= SourceContext._(
  __shingaHost('runtime.info', null)! as Map<Object?, Object?>,
);

final class _SnapshotSettings implements SourceSettings {
  const _SnapshotSettings();

  @override
  Future<T?> get<T extends Object>(String id) async {
    final requested = T == String
        ? 'String'
        : T == bool
        ? 'bool'
        : T == num
        ? 'num'
        : T.toString() == 'List<String>'
        ? 'List<String>'
        : 'unsupported';
    final response = __shingaHost('settings.get', {'id': id, 'type': requested});
    final data = response! as Map<Object?, Object?>;
    final code = data['code'];
    if (code is String) throw SourceSettingsException(code);
    final value = data['value'];
    return (value is List ? List<String>.unmodifiable(value.cast<String>()) : value) as T?;
  }
}

final class _HostStorage implements SourceStorage {
  const _HostStorage();

  Future<Object?> _call(String method, Object? payload) async {
    // The interpreter's native bridge may complete asynchronously; Dart's await
    // also accepts its synchronous Object? result on the native SDK path.
    // ignore: await_only_futures
    final response = await __shingaHost('storage.$method', payload);
    final data = response! as Map<Object?, Object?>;
    final errorCode = data['code'];
    if (errorCode is String) throw SourceStorageException(errorCode);
    return data['value'];
  }

  void _validateValue(Object value) {
    try {
      const BoundedJsonCodec(maxBytes: 32 * 1024, hardMaxBytes: 256 * 1024).measure(value);
    } on PluginProtocolException {
      throw const SourceStorageException('storage.invalid_value');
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
    for (final operation in operations) {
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

final class _HostLogger implements SourceLogger {
  const _HostLogger();

  void _emit(String level, String message, Map<String, JsonValue>? details) {
    __shingaHost('logger.write', {'level': level, 'message': message, 'details': details});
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

/// Base contract implemented by one plugin entry `SourceProvider`.
abstract class SourceProviderBase {
  /// Creates a provider with an inherited read-only invocation context.
  SourceProviderBase();

  /// Capabilities shared by providers running inside this worker invocation.
  SourceContext get context => _sourceContext();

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
