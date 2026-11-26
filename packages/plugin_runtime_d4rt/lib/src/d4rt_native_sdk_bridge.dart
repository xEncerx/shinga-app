import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart'
    show BoundedNativeGraph, PluginProtocolException;
import 'package:shinga_plugin_sdk/native_runtime.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

const _sdkUri = 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

/// Registers declaration-derived SDK adapters with host-only members removed.
void registerD4rtNativeSdk(D4rt interpreter, SourceContext context) =>
    _registerSdk(interpreter, _NativeProviderReceiver(context));

/// Registers metadata-only SDK bindings without creating host capabilities.
void registerD4rtSdkInspection(D4rt interpreter) => _registerSdk(interpreter, null);

void _registerSdk(D4rt interpreter, _NativeProviderReceiver? receiver) {
  void addClass(BridgedClass bridge) {
    final hostOnly = bridge.nativeType == SourceContext || bridge.nativeType == SourceRuntimeInfo;
    final constructors = <String, BridgedConstructorCallable>{
      if (!hostOnly)
        for (final entry in bridge.constructors.entries)
          if (!entry.key.startsWith('_'))
            entry.key: (visitor, positional, named) {
              if (!closedStorageOperationTypes.contains(bridge.name)) {
                _admitArguments(bridge, positional, named);
              }
              return entry.value(visitor, positional, named);
            },
    };
    if (bridge.nativeType == SourceProviderBase && receiver != null) {
      constructors[''] = (_, positional, named) {
        if (positional.isNotEmpty || named.isNotEmpty) {
          throw ArgumentError('SourceProviderBase takes no arguments');
        }
        return receiver;
      };
    }
    interpreter.registerBridgedClass(
      BridgedClass(
        nativeType: bridge.nativeType,
        name: bridge.name,
        nativeNames: bridge.nativeNames,
        isSubtypeOfFunc: bridge.isSubtypeOfFunc,
        typeParameterCount: bridge.typeParameterCount,
        canBeUsedAsMixin: bridge.canBeUsedAsMixin,
        enumMixinMetadata: bridge.enumMixinMetadata,
        constantConstructors: bridge.constantConstructors.where(constructors.containsKey).toSet(),
        constructors: constructors,
        methods: {
          for (final entry in bridge.methods.entries)
            entry.key: (visitor, target, positional, named) {
              if (bridge.nativeType == SourceStorage) {
                if (_nativeValue(target) is SourceStorage &&
                    entry.key == 'batch' &&
                    positional.length == 1 &&
                    nativeStorageBatchTooLarge(_nativeValue(positional.single))) {
                  return Future<void>.error(const SourceStorageException('storage.invalid_value'));
                }
              } else if (bridge.nativeType == SourceLogger) {
                final message = positional.isEmpty ? null : _nativeValue(positional.first);
                final details = positional.length < 2 ? null : _nativeValue(positional[1]);
                final logger = _nativeValue(target);
                if (logger is! SourceLogger || !nativeLoggerAcceptsOuterShape(message, details)) {
                  return entry.value(visitor, target, positional, named);
                }
                try {
                  _measureArguments(positional, named);
                } on PluginProtocolException {
                  recordRejectedNativeLog(logger);
                  return null;
                }
              } else {
                _admitArguments(bridge, positional, named);
              }
              return entry.value(visitor, target, positional, named);
            },
        },
        genericMethods: {
          for (final entry in bridge.genericMethods.entries)
            entry.key: (visitor, target, positional, named, types) {
              _admitArguments(bridge, positional, named);
              return entry.value(visitor, target, positional, named, types);
            },
        },
        getters: bridge.getters,
        setters: {
          for (final entry in bridge.setters.entries)
            entry.key: (visitor, target, value) {
              _admitArguments(bridge, [value], const {});
              entry.value(visitor, target, value);
            },
        },
        staticMethods: {
          for (final entry in bridge.staticMethods.entries)
            entry.key: (visitor, positional, named) {
              _admitArguments(bridge, positional, named);
              return entry.value(visitor, positional, named);
            },
        },
        staticGetters: bridge.staticGetters,
        staticSetters: {
          for (final entry in bridge.staticSetters.entries)
            entry.key: (visitor, value) {
              _admitArguments(bridge, [value], const {});
              entry.value(visitor, value);
            },
        },
      ),
      _sdkUri,
    );
  }

  void addEnum<T extends Enum>(BridgedEnumDefinition<T> bridge) =>
      interpreter.registerBridgedEnum(bridge, _sdkUri);

  interpreter.registerBridgedClass(
    BridgedClass(
      nativeType: SourceSettings,
      name: 'SourceSettings',
      isSubtypeOfFunc: (value) => value is SourceSettings,
      genericMethods: {
        'get': (visitor, target, positional, named, typeArguments) {
          positional.requireExactCount(1, 'SourceSettings.get');
          if (named.isNotEmpty) throw ArgumentError('SourceSettings.get takes no named arguments');
          return readNativeSourceSetting(
            target.asTarget<SourceSettings>('SourceSettings'),
            positional.required<String>(0, 'id'),
            _settingType(typeArguments),
          );
        },
      },
    ),
    _sdkUri,
  );

  registerSourceModelsGeneratedBridges(addClass, addEnum);
  registerSourceContextGeneratedBridges(addClass, addEnum);
  registerSourceExceptionsGeneratedBridges(addClass, addEnum);
  registerSourceHttpGeneratedBridges(addClass, addEnum);
  registerSourceLoggerGeneratedBridges(addClass, addEnum);
  registerSourceStorageGeneratedBridges(addClass, addEnum);
  registerSourceRuntimeInfoGeneratedBridges(addClass, addEnum);
  registerSourceSettingsExceptionGeneratedBridges(addClass, addEnum);
  registerSourceStorageExceptionGeneratedBridges(addClass, addEnum);
  registerStorageOperationGeneratedBridges(addClass, addEnum);
  registerLocaleTagGeneratedBridges(addClass, addEnum);
  registerLocalizedTextGeneratedBridges(addClass, addEnum);
}

void _admitArguments(
  BridgedClass bridge,
  List<Object?> positional,
  Map<String, Object?> named,
) {
  try {
    _measureArguments(positional, named);
  } on PluginProtocolException {
    if (closedSourceHttpTypes.contains(bridge.name) || bridge.nativeType == SourceHttp) {
      throw SourceHttpException('http.invalid_request');
    }
    throw NativeModelValidationError('Native SDK arguments exceed resource limits');
  }
}

void _measureArguments(List<Object?> positional, Map<String, Object?> named) {
  Iterable<Object?> roots() sync* {
    yield* positional;
    yield* named.values;
  }

  const BoundedNativeGraph(maxBytes: PluginProtocolLimits.maxInputBytes).measureRoots(
    roots(),
    (value, add) {
      if (!visitSourceNativeGraph(value, add) && !visitSourceHttpNativeGraph(value, add)) {
        visitStorageOperationNativeGraph(value, add);
      }
      // Unknown values are left to the generated adapter's type checks.
      return true;
    },
    normalize: _nativeValue,
  );
}

Object? _nativeValue(Object? value) => switch (value) {
  BridgedInstance instance => instance.nativeObject,
  BridgedEnumValue enumValue => enumValue.nativeValue,
  _ => value,
};

Type _settingType(List<RuntimeType>? arguments) {
  if (arguments == null || arguments.length != 1) return Object;
  final type = arguments.single;
  if (enumTypesEquivalent(type, const NamedRuntimeType('String'))) return String;
  if (enumTypesEquivalent(type, const NamedRuntimeType('bool'))) return bool;
  if (enumTypesEquivalent(type, const NamedRuntimeType('num'))) return num;
  if (enumTypesEquivalent(
    type,
    AppliedRuntimeType(const NamedRuntimeType('List'), [const NamedRuntimeType('String')]),
  )) {
    return List<String>;
  }
  return Object;
}

final class _NativeProviderReceiver extends SourceProviderBase {
  _NativeProviderReceiver(this._context);
  final SourceContext _context;

  @override
  SourceContext get context => _context;

  Never _wrongDispatch() => throw StateError('Provider overrides require interpreted invocation');

  @override
  Future<SourceSearchSchema> getSearchSchema() => _wrongDispatch();

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) => _wrongDispatch();

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) => _wrongDispatch();
}
