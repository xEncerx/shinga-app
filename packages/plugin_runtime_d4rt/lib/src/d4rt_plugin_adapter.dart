import 'dart:convert';
import 'dart:typed_data';

import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_plugin_api_v1_profile.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_plugin_conformance.dart';
import 'package:plugin_runtime_d4rt/src/generated/sdk_source.dart';

/// Validated cooperative controls applied by the D4rt adapter.
final class D4rtExecutionPolicy {
  /// Creates a policy within the D4rt adapter's release ceilings.
  factory D4rtExecutionPolicy({required int maxSteps, required Duration timeout}) {
    if (maxSteps <= 0 || maxSteps > maxAllowedSteps) {
      throw ArgumentError.value(maxSteps, 'maxSteps', 'must be within 1..10000000');
    }
    if (timeout <= Duration.zero || timeout > maxAllowedTimeout) {
      throw ArgumentError.value(timeout, 'timeout', 'must be within 1 microsecond and 30 seconds');
    }
    return D4rtExecutionPolicy._(maxSteps: maxSteps, timeout: timeout);
  }

  /// Creates the default bounded policy used by the D4rt adapter.
  const D4rtExecutionPolicy.defaults() : maxSteps = 100000, timeout = const Duration(seconds: 2);

  const D4rtExecutionPolicy._({required this.maxSteps, required this.timeout});

  /// Maximum supported cooperative interpreter step budget.
  static const int maxAllowedSteps = 10000000;

  /// Maximum supported cooperative interpreter timeout.
  static const Duration maxAllowedTimeout = Duration(seconds: 30);

  /// Maximum cooperative interpreter steps for one invocation.
  final int maxSteps;

  /// Cooperative timeout clamped to the shared absolute hard deadline.
  final Duration timeout;
}

/// Registers exact Plugin API-v1 Dart preflight and D4rt worker behavior.
final class D4rtPluginAdapter implements PluginRuntimeAdapter {
  /// Creates an adapter with bounded source and cooperative execution policy.
  factory D4rtPluginAdapter({
    D4rtExecutionPolicy policy = const D4rtExecutionPolicy.defaults(),
    int maxSourceBytes = defaultMaxSourceBytes,
  }) {
    if (maxSourceBytes <= 0 || maxSourceBytes > defaultMaxSourceBytes) {
      throw ArgumentError.value(
        maxSourceBytes,
        'maxSourceBytes',
        'must be within 1..262144',
      );
    }
    final identity = const D4rtPluginApiV1Profile().bridgeForRuntime('d4rt');
    if (identity == null) {
      throw StateError('The D4rt Plugin API-v1 profile has no D4rt bridge.');
    }
    return D4rtPluginAdapter._(
      apiV1Bridge: _D4rtPluginApiV1Bridge(
        identity: identity,
        policy: policy,
        maxSourceBytes: maxSourceBytes,
      ),
    );
  }

  D4rtPluginAdapter._({required _D4rtPluginApiV1Bridge apiV1Bridge})
    : _id = apiV1Bridge.identity.runtimeAdapterId,
      _bridges = {
        (apiV1Bridge.identity.pluginApiVersion, apiV1Bridge.identity.runtimeProfileId): apiV1Bridge,
      };

  /// Maximum exact UTF-8 bytes in the author entry.
  static const int defaultMaxSourceBytes = 256 * 1024;

  final Map<(int, String), PluginRuntimeBridge> _bridges;
  final String _id;

  @override
  String get id => _id;

  @override
  Set<String> get entryExtensions => const {'.dart'};

  @override
  PluginRuntimeBridge? bridgeFor(PluginRuntimeBridgeIdentity identity) {
    if (identity.runtimeAdapterId != id) return null;
    return _bridges[(identity.pluginApiVersion, identity.runtimeProfileId)];
  }
}

final class _D4rtPluginApiV1Bridge implements PluginRuntimeBridge {
  _D4rtPluginApiV1Bridge({
    required this.identity,
    required this.policy,
    required this.maxSourceBytes,
  });

  final D4rtExecutionPolicy policy;
  final int maxSourceBytes;

  @override
  final PluginRuntimeBridgeIdentity identity;

  @override
  Future<PluginArtifactBuildResult> inspect(
    PluginPackageReader package,
    PluginManifest manifest,
    PluginApiAdapter apiAdapter,
  ) async {
    final List<int> bytes;
    try {
      bytes = await package.readBytes(manifest.entry.value, maxBytes: maxSourceBytes);
    } on PluginPackageReadException catch (error) {
      return PluginArtifactBuildResult.failure([_readDiagnostic(error, maxSourceBytes)]);
    }
    if (_hasUtf8Bom(bytes)) {
      return PluginArtifactBuildResult.failure([
        PackageDiagnostic.error(
          code: 'plugin.source.bom_forbidden',
          message: 'Dart source must not begin with a UTF-8 BOM.',
          relativePath: manifest.entry.value,
        ),
      ]);
    }
    if (bytes.contains(0)) {
      return PluginArtifactBuildResult.failure([
        PackageDiagnostic.error(
          code: 'plugin.source.nul_forbidden',
          message: 'Dart source must not contain embedded NUL bytes.',
          relativePath: manifest.entry.value,
        ),
      ]);
    }
    final String source;
    try {
      source = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      return PluginArtifactBuildResult.failure([
        PackageDiagnostic.error(
          code: 'plugin.source.invalid_utf8',
          message: 'Dart source must be complete strict UTF-8.',
          relativePath: manifest.entry.value,
        ),
      ]);
    }
    final diagnostics = const D4rtPluginConformanceInspector().inspect(
      source,
      relativePath: manifest.entry.value,
      apiAdapter: apiAdapter,
      runtimeBridgeIdentity: identity,
      sdkSources: apiV1SdkSources,
    );
    if (diagnostics.hasErrors) return PluginArtifactBuildResult.failure(diagnostics);
    return PluginArtifactBuildResult.success(bytes, diagnostics: diagnostics);
  }

  @override
  Object? createWorkerPayload(PluginExecutableArtifact artifact) {
    if (artifact.pluginApiVersion != identity.pluginApiVersion ||
        artifact.adapterId != identity.runtimeAdapterId ||
        artifact.runtimeProfileId != identity.runtimeProfileId) {
      throw StateError('Artifact does not belong to this exact D4rt profile.');
    }
    return <String, Object?>{
      'entryBytes': artifact.copyEntryBytes(),
      'maxSteps': policy.maxSteps,
      'timeoutMicroseconds': policy.timeout.inMicroseconds,
    };
  }

  @override
  PluginWorkerEntrypoint get workerEntrypoint => _runD4rtApiV1;
}

Future<PluginInvocationResponse> _runD4rtApiV1(
  PluginWorkerContext context,
  Object? adapterPayload,
) async {
  try {
    if (adapterPayload is! Map<Object?, Object?> ||
        adapterPayload['entryBytes'] is! Uint8List ||
        adapterPayload['maxSteps'] is! int ||
        adapterPayload['timeoutMicroseconds'] is! int) {
      return _engineFailure('adapter.payload_invalid');
    }
    final authorSource = utf8.decode(
      adapterPayload['entryBytes']! as Uint8List,
      allowMalformed: false,
    );
    final remaining = context.deadlineEpochMicroseconds - DateTime.now().microsecondsSinceEpoch;
    if (remaining <= 0) return _timeoutFailure('invocation.hard_timeout');
    final configured = adapterPayload['timeoutMicroseconds']! as int;
    final cooperative = configured < remaining ? configured : remaining;
    final sources = <String, String>{
      ...apiV1SdkSources,
      apiV1AuthorUri: authorSource,
    };
    final interpreter = D4rt()
      ..registertopLevelFunction('__shingaHost', (visitor, args, named, types) {
        if (args.length != 2 || args.first is! String) {
          context.hostCall('invalid', null);
          return null;
        }
        return context.hostCall(args.first! as String, args.last);
      });
    final result = await Future<Object?>.value(
      interpreter.execute(
            library: apiV1DispatcherUri,
            sources: sources,
            name: apiV1DispatcherFunction,
            positionalArgs: [context.request.method, context.request.params],
            // Keep the security boundary explicit even though D4rt defaults to false.
            // ignore: avoid_redundant_argument_values
            allowFileSystemImports: false,
            maxSteps: adapterPayload['maxSteps']! as int,
            timeout: Duration(microseconds: cooperative),
            onPrint: (_) {},
          )
          as Object?,
    );
    return _decodeDispatcherOutcome(result);
  } on ExecutionLimitException {
    return _executionFailure();
  } on ExecutionTimeoutException {
    return _timeoutFailure('execution.d4rt_timeout');
  } on SourceCodeException {
    return _engineFailure('engine.source_failure');
  } on FormatException {
    return _engineFailure('engine.source_failure');
  } on RuntimeError {
    return _pluginFailure('plugin.exception');
  } on Object {
    return _engineFailure('engine.failure');
  }
}

PluginInvocationResponse _decodeDispatcherOutcome(Object? value) {
  if (value is! Map<Object?, Object?> || value['kind'] is! String) {
    return _protocolFailure('worker.message_invalid');
  }
  switch (value['kind']) {
    case 'success':
      if (value.length != 2 || !value.containsKey('value')) {
        return _protocolFailure('worker.message_invalid');
      }
      return PluginInvocationResponse.success(value['value']);
    case 'failure':
      if (value.length != 3 || value['category'] is! String || value['code'] is! String) {
        return _protocolFailure('worker.message_invalid');
      }
      final category = switch (value['category']) {
        'pluginException' => PluginErrorCategory.pluginException,
        'protocolViolation' => PluginErrorCategory.protocolViolation,
        _ => null,
      };
      if (category == null) return _protocolFailure('worker.message_invalid');
      try {
        return PluginInvocationResponse.failure(
          PluginError(category: category, code: value['code']! as String),
        );
      } on PluginProtocolException {
        return _protocolFailure('worker.message_invalid');
      }
    default:
      return _protocolFailure('worker.message_invalid');
  }
}

PackageDiagnostic _readDiagnostic(PluginPackageReadException error, int maxBytes) {
  final (code, message) = switch (error.failure) {
    PluginPackageReadFailure.notFound => (
      'plugin.source.entry_missing',
      'The declared Dart entry does not exist.',
    ),
    PluginPackageReadFailure.notFile => (
      'plugin.source.entry_not_file',
      'The declared Dart entry must be a regular file.',
    ),
    PluginPackageReadFailure.tooLarge => (
      'plugin.source.entry_too_large',
      'The Dart entry must not exceed $maxBytes bytes.',
    ),
    PluginPackageReadFailure.symbolicLink => (
      'plugin.source.entry_link_forbidden',
      'The declared Dart entry must not be a link.',
    ),
    PluginPackageReadFailure.invalidPath || PluginPackageReadFailure.outsidePackage => (
      'plugin.source.entry_path_invalid',
      'The declared Dart entry path is unsafe.',
    ),
    PluginPackageReadFailure.changedDuringRead => (
      'plugin.source.entry_changed_during_read',
      'The declared Dart entry changed while it was read.',
    ),
    PluginPackageReadFailure.pathCaseMismatch => (
      'plugin.source.entry_path_case_mismatch',
      'The declared Dart entry path must match exact casing.',
    ),
    PluginPackageReadFailure.io => (
      'plugin.source.entry_unreadable',
      'The declared Dart entry could not be read.',
    ),
  };
  return PackageDiagnostic.error(code: code, message: message, relativePath: error.relativePath);
}

bool _hasUtf8Bom(List<int> bytes) {
  return bytes.length >= 3 && bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf;
}

PluginInvocationResponse _pluginFailure(String code) {
  return PluginInvocationResponse.failure(
    PluginError(category: PluginErrorCategory.pluginException, code: code),
  );
}

PluginInvocationResponse _protocolFailure(String code) {
  return PluginInvocationResponse.failure(
    PluginError(category: PluginErrorCategory.protocolViolation, code: code),
  );
}

PluginInvocationResponse _executionFailure() {
  return PluginInvocationResponse.failure(
    PluginError(
      category: PluginErrorCategory.executionLimit,
      code: 'execution.step_limit',
    ),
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
