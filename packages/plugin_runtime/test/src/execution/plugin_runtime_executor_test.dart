import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:test/test.dart';

void main() {
  test('invalid API params are rejected before scheduling or spawning', () async {
    final setup = await _setup('success');
    var spawned = false;
    final response = await runZoned(
      () => setup.executor.invoke(
        _invocation(setup.artifact, method: 'search', params: const {'wrong': true}),
      ),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (Future<dynamic> Function() spawn) {
          spawned = true;
          return spawn();
        },
      },
    );

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.params_invalid');
    expect(spawned, isFalse);
    expect(setup.scheduler.active, 0);
  });

  test('artifact profile mismatch is rejected before admission or spawn', () async {
    final setup = await _setup('success');
    var spawned = false;
    final executor = PluginRuntimeExecutor(
      apiRegistry: PluginApiRegistry.builtIn(PluginWireProtocolRegistry.builtIn()),
      adapters: PluginRuntimeAdapterRegistry(const []),
      scheduler: setup.scheduler,
    );

    final response = await runZoned(
      () => executor.invoke(_invocation(setup.artifact)),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (Future<Isolate> Function() spawn) {
          spawned = true;
          return spawn();
        },
      },
    );

    expect(response.error?.category, PluginErrorCategory.engineFailure);
    expect(response.error?.code, 'adapter.profile_invalid');
    expect(spawned, isFalse);
    expect(setup.scheduler.active, 0);
  });

  test('real worker returns a validated result and releases physical capacity', () async {
    final setup = await _setup('success');

    final response = await setup.executor.invoke(_invocation(setup.artifact));

    expect(response.isSuccess, isTrue);
    expect(response.result, {
      'types': <Object?>[],
      'statuses': <Object?>[],
      'genres': <Object?>[],
      'categories': <Object?>[],
      'sorts': <Object?>[],
      'customFilters': <Object?>[],
    });
    expect(setup.scheduler.active, 0);
  });

  test('passes pre-admission canonical params through the worker request', () async {
    final setup = await _setup('validate-params');
    final params = <String, Object?>{
      'filters': <String, Object?>{
        'types': <Object?>[],
        'statuses': <Object?>[],
        'genres': <Object?>[],
        'categories': <Object?>[],
      },
      'customFilters': <String, Object?>{
        'language': <String, Object?>{'value': 'en'},
      },
    };

    final response = await setup.executor.invoke(
      _invocation(setup.artifact, method: 'search', params: params),
    );

    expect(response.isSuccess, isTrue);
    expect(response.result, {'items': <Object?>[]});
    expect(setup.scheduler.active, 0);
  });

  test('malformed worker success becomes api.result_invalid after cleanup', () async {
    final setup = await _setup('malformed-result');

    final response = await setup.executor.invoke(_invocation(setup.artifact));

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.result_invalid');
    expect(setup.scheduler.active, 0);
  });

  test('adapter payload failure is distinct from request wire rejection', () async {
    final payloadSetup = await _setup('payload-error');
    final payloadResponse = await payloadSetup.executor.invoke(
      _invocation(payloadSetup.artifact),
    );
    final wireSetup = await _setup(
      'success',
      wireProtocols: PluginWireProtocolRegistry([const _RejectingRequestWireProtocol()]),
    );
    var spawned = false;
    final wireResponse = await runZoned(
      () => wireSetup.executor.invoke(_invocation(wireSetup.artifact)),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (Future<Isolate> Function() spawn) {
          spawned = true;
          return spawn();
        },
      },
    );

    expect(payloadResponse.error?.category, PluginErrorCategory.engineFailure);
    expect(payloadResponse.error?.code, 'adapter.payload_invalid');
    expect(payloadSetup.scheduler.active, 0);
    expect(wireResponse.error?.category, PluginErrorCategory.protocolViolation);
    expect(wireResponse.error?.code, 'invocation.request_invalid');
    expect(wireSetup.scheduler.active, 0);
    expect(spawned, isFalse);
  });

  test('cancellation claims one terminal outcome and leaves no active worker', () async {
    final setup = await _setup('success');
    final cancellation = PluginCancellationController()..cancel();

    final response = await setup.executor.invoke(
      _invocation(setup.artifact, cancellation: cancellation.token),
    );

    expect(response.error?.code, 'invocation.cancelled');
    expect(setup.scheduler.active, 0);
  });

  test('cancellation before a delayed spawn prevents physical worker creation', () async {
    final setup = await _setup('success');
    final cancellation = PluginCancellationController();
    final spawnerResult = Completer<Isolate>();
    Future<Isolate> Function()? delayedSpawn;
    final pending = runZoned(
      () => setup.executor.invoke(
        _invocation(setup.artifact, cancellation: cancellation.token),
      ),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (Future<Isolate> Function() spawn) {
          delayedSpawn = spawn;
          return spawnerResult.future;
        },
      },
    );
    while (delayedSpawn == null) {
      await Future<void>.delayed(Duration.zero);
    }

    cancellation.cancel();
    final response = await pending;
    final rejectedSpawn = delayedSpawn!();
    spawnerResult.completeError(StateError('delayed test spawner stopped'));

    expect(response.error?.code, 'invocation.cancelled');
    await expectLater(rejectedSpawn, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(setup.scheduler.active, 0);
  });

  test('queue time does not consume the admitted worker deadline', () async {
    final setup = await _setup('success');
    final blocker = (await setup.scheduler.schedule('blocker')).lease!;
    final pending = setup.executor.invoke(
      _invocation(
        setup.artifact,
        hardDeadline: const Duration(milliseconds: 30),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    blocker.releaseConfirmed();

    final response = await pending;

    expect(response.isSuccess, isTrue);
    expect(setup.scheduler.active, 0);
  });

  test('hard timeout claims once and releases only after worker exit', () async {
    final setup = await _setup('never');

    final response = await setup.executor.invoke(
      _invocation(
        setup.artifact,
        hardDeadline: const Duration(milliseconds: 30),
      ),
    );

    expect(response.error?.category, PluginErrorCategory.timeout);
    expect(response.error?.code, 'invocation.hard_timeout');
    expect(setup.scheduler.active, 0);
    expect(setup.scheduler.quarantined, 0);
  });

  test('memory and directory readers accept the same nested two-file package', () async {
    final composition = _fixtureComposition();
    final memory = _fixturePackage(
      entry: 'src/index.dart',
      directories: const {'src', 'empty', 'nested/empty'},
    );
    final root = await Directory.systemTemp.createTemp('plugin-runtime-inspection-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/src').create(recursive: true);
    await Directory('${root.path}/empty/nested').create(recursive: true);
    await File(
      '${root.path}/manifest.json',
    ).writeAsString(_fixtureManifest(entry: 'src/index.dart'));
    await File('${root.path}/src/index.dart').writeAsString('success');

    final memoryResult = await composition.inspector.inspect(memory);
    final directoryResult = await composition.inspector.inspect(
      DirectoryPluginPackageReader(root),
    );

    expect(memoryResult, isA<ValidPluginPackage>());
    expect(directoryResult, isA<ValidPluginPackage>());
    expect(
      (memoryResult as ValidPluginPackage).artifact.copyEntryBytes(),
      (directoryResult as ValidPluginPackage).artifact.copyEntryBytes(),
    );
  });

  test('extra regular file fails closed before adapter execution', () async {
    final composition = _fixtureComposition();

    final result = await composition.inspector.inspect(
      _fixturePackage(extraFiles: {'extra.txt': utf8.encode('extra')}),
    );

    expect(result, isA<InvalidPluginPackage>());
    expect(result.diagnostics.map((item) => item.code), contains('plugin.package.shape_invalid'));
  });

  test('artifact owns one immutable author entry snapshot', () async {
    final composition = _fixtureComposition();
    final source = utf8.encode('success');
    final reader = MemoryPluginPackageReader(
      files: {
        pluginManifestPath: utf8.encode(_fixtureManifest()),
        'index.dart': source,
      },
    );
    final result = await composition.inspector.inspect(reader) as ValidPluginPackage;
    source.fillRange(0, source.length, 0);
    final first = result.artifact.copyEntryBytes();
    first.fillRange(0, first.length, 0);

    expect(utf8.decode(result.artifact.copyEntryBytes()), 'success');
  });

  test('unsupported API and unsupported entry never mint an artifact', () async {
    final composition = _fixtureComposition();
    final unsupportedApi = MemoryPluginPackageReader(
      files: {
        pluginManifestPath: utf8.encode(
          _fixtureManifest().replaceFirst('"pluginApiVersion":1', '"pluginApiVersion":2'),
        ),
        'index.dart': utf8.encode('success'),
      },
    );

    final apiResult = await composition.inspector.inspect(unsupportedApi);
    final extensionResult = await composition.inspector.inspect(
      _fixturePackage(entry: 'index.js'),
    );

    expect(apiResult, isA<InvalidPluginPackage>());
    expect(extensionResult, isA<InvalidPluginPackage>());
  });
}

Future<
  ({
    PluginRuntimeExecutor executor,
    PluginExecutableArtifact artifact,
    PluginInvocationScheduler scheduler,
  })
>
_setup(
  String mode, {
  PluginWireProtocolRegistry? wireProtocols,
}) async {
  final composition = _fixtureComposition(wireProtocols: wireProtocols);
  final inspected = await composition.inspector.inspect(_fixturePackage(source: mode));
  final scheduler = PluginInvocationScheduler();
  return (
    executor: PluginRuntimeExecutor(
      apiRegistry: composition.apiRegistry,
      adapters: composition.adapters,
      scheduler: scheduler,
    ),
    artifact: (inspected as ValidPluginPackage).artifact,
    scheduler: scheduler,
  );
}

({
  PluginPackageInspector inspector,
  PluginApiRegistry apiRegistry,
  PluginRuntimeAdapterRegistry adapters,
})
_fixtureComposition({PluginWireProtocolRegistry? wireProtocols}) {
  final wire = wireProtocols ?? PluginWireProtocolRegistry.builtIn();
  final api = PluginApiRegistry.builtIn(wire);
  final adapters = PluginRuntimeAdapterRegistry([_FixtureRuntimeAdapter()]);
  return (
    inspector: PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      apiRegistry: api,
      adapterRegistry: adapters,
    ),
    apiRegistry: api,
    adapters: adapters,
  );
}

MemoryPluginPackageReader _fixturePackage({
  String entry = 'index.dart',
  String source = 'success',
  Map<String, List<int>> extraFiles = const {},
  Set<String> directories = const {},
}) {
  return MemoryPluginPackageReader(
    files: {
      pluginManifestPath: utf8.encode(_fixtureManifest(entry: entry)),
      entry: utf8.encode(source),
      ...extraFiles,
    },
    directories: directories,
  );
}

String _fixtureManifest({String entry = 'index.dart'}) {
  return jsonEncode({
    'manifestVersion': 1,
    'id': 'dev.shinga.fixture',
    'name': 'Fixture',
    'version': '1.0.0',
    'pluginApiVersion': 1,
    'entry': entry,
  });
}

final class _FixtureRuntimeAdapter implements PluginRuntimeAdapter {
  @override
  String get id => 'fixture';

  @override
  Set<String> get entryExtensions => const {'.dart'};

  @override
  String get runtimeProfileId => 'fixture.api-v1';

  @override
  bool supportsApi(PluginApiAdapter apiAdapter) => apiAdapter is PluginApiV1Adapter;

  @override
  Future<PluginArtifactBuildResult> inspect(
    PluginPackageReader package,
    PluginManifest manifest,
  ) async {
    final bytes = await package.readBytes(manifest.entry.value, maxBytes: 256 * 1024);
    return PluginArtifactBuildResult.success(bytes);
  }

  @override
  Object? createWorkerPayload(PluginExecutableArtifact artifact) {
    final payload = utf8.decode(artifact.copyEntryBytes());
    if (payload == 'payload-error') throw StateError('fixture payload failure');
    return payload;
  }

  @override
  PluginWorkerEntrypoint get workerEntrypoint => _fixtureWorkerEntrypoint;
}

Future<PluginInvocationResponse> _fixtureWorkerEntrypoint(
  PluginWorkerContext context,
  Object? payload,
) async {
  if (payload == 'never') await Completer<void>().future;
  if (payload == 'validate-params') {
    final expected = <String, Object?>{
      'filters': <String, Object?>{
        'types': <Object?>[],
        'statuses': <Object?>[],
        'genres': <Object?>[],
        'categories': <Object?>[],
      },
      'customFilters': <String, Object?>{
        'language': <String, Object?>{'value': 'en'},
      },
    };
    if (context.request.method != 'search' || !_deepEquals(context.request.params, expected)) {
      return PluginInvocationResponse.failure(
        PluginError(category: PluginErrorCategory.engineFailure, code: 'fixture.params_changed'),
      );
    }
    return PluginInvocationResponse.success(const {'items': <Object?>[]});
  }
  return switch (payload) {
    'malformed-result' => PluginInvocationResponse.success(const {'wrong': true}),
    'plugin-failure' => PluginInvocationResponse.failure(
      PluginError(category: PluginErrorCategory.pluginException, code: 'fixture.failure'),
    ),
    _ => PluginInvocationResponse.success(const {
      'types': <Object?>[],
      'statuses': <Object?>[],
      'genres': <Object?>[],
      'categories': <Object?>[],
      'sorts': <Object?>[],
      'customFilters': <Object?>[],
    }),
  };
}

bool _deepEquals(Object? left, Object? right) {
  if (left is Map<Object?, Object?> && right is Map<Object?, Object?>) {
    return left.length == right.length &&
        left.keys.every(
          (key) => right.containsKey(key) && _deepEquals(left[key], right[key]),
        );
  }
  if (left is List<Object?> && right is List<Object?>) {
    return left.length == right.length &&
        List.generate(left.length, (index) => index).every(
          (index) => _deepEquals(left[index], right[index]),
        );
  }
  return left == right;
}

PluginInvocation _invocation(
  PluginExecutableArtifact artifact, {
  String method = 'getSearchSchema',
  Object? params,
  PluginCancellationToken? cancellation,
  Duration hardDeadline = const Duration(seconds: 2),
}) {
  return PluginInvocation(
    artifact: artifact,
    request: PluginInvocationRequestV1(
      invocationId: 'invoke-1',
      pluginId: artifact.pluginId,
      pluginVersion: artifact.pluginVersion,
      pluginApiVersion: artifact.pluginApiVersion,
      method: method,
      params: params,
    ),
    limits: PluginInvocationLimits(hardDeadline: hardDeadline),
    cancellationToken: cancellation,
  );
}

final class _RejectingRequestWireProtocol implements PluginWireProtocol {
  const _RejectingRequestWireProtocol();

  static const PluginWireProtocolV1 _delegate = PluginWireProtocolV1();

  @override
  int get version => 1;

  @override
  PluginInvocationRequest decodeInvocationRequest(Object? value) {
    return _delegate.decodeInvocationRequest(value);
  }

  @override
  PluginInvocationResponse decodeInvocationResponse(Object? value) {
    return _delegate.decodeInvocationResponse(value);
  }

  @override
  Map<String, Object?> encodeInvocationRequest(PluginInvocationRequest request) {
    throw const PluginProtocolException('fixture.request_rejected');
  }

  @override
  Map<String, Object?> encodeInvocationResponse(PluginInvocationResponse response) {
    return _delegate.encodeInvocationResponse(response);
  }

  @override
  PluginInvocationResponse createInvocationFailure(PluginError error) {
    return _delegate.createInvocationFailure(error);
  }
}
