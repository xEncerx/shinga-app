import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:plugin_protocol/plugin_http.dart';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime/src/execution/plugin_host_bridge.dart';
import 'package:test/test.dart';

void main() {
  test('mixed storage and HTTP replies consume one 256-call budget', () async {
    final port = ReceivePort();
    final events = StreamIterator<Object?>(port);
    final context = PluginWorkerContext(
      request: const _DirectRequest(),
      deadlineEpochMicroseconds: DateTime.now().microsecondsSinceEpoch + 5000000,
      supervisorPort: port.sendPort,
      allowedOperations: {PluginHostOperation.storageHas, PluginHostOperation.httpSend},
      snapshot: PluginWorkerEnvironment(
        PluginHostSnapshot(settings: {}, platform: 'windows', locale: LocaleTag.tryParse('en')!),
        {'storage', 'http'},
      ),
    );
    try {
      expect(await events.moveNext(), isTrue);
      final replies = (events.current! as PluginWorkerReady).replyPort;
      for (var index = 0; index < 256; index++) {
        final pending =
            context.hostCall(
                  index.isEven ? 'storage.has' : 'http.send',
                  index.isEven
                      ? {'key': 'item'}
                      : {
                          'method': 'GET',
                          'url': 'https://api.example.com/',
                          'responseKind': 'bytes',
                          'followRedirects': true,
                          'query': <Object?>[],
                          'defaults': <String, String>{},
                          'headers': <String, String>{},
                          'timeoutMicros': null,
                          'body': null,
                        },
                )!
                as Future<Object?>;
        expect(await events.moveNext(), isTrue);
        final event = events.current!;
        if (event is PluginWorkerCall) {
          replies.send(
            PluginHostReply(event.invocationId, event.callId, PluginStorageSuccess(false)),
          );
        } else {
          final http = event as PluginWorkerHttpCall;
          replies.send(
            PluginHttpReply(
              http.invocationId,
              http.callId,
              const PluginHttpFailure(PluginHttpErrorCode.denied),
            ),
          );
        }
        expect(await pending, index.isEven ? {'value': false} : {'code': 'http.denied'});
      }
      context.hostCall('http.send', {
        'method': 'GET',
        'url': 'https://api.example.com/',
        'responseKind': 'bytes',
        'followRedirects': true,
        'query': <Object?>[],
        'defaults': <String, String>{},
        'headers': <String, String>{},
        'timeoutMicros': null,
        'body': null,
      });
      expect(await events.moveNext(), isTrue);
      expect(events.current, isA<PluginWorkerViolation>());
    } finally {
      context.close();
      await events.cancel();
      port.close();
    }
  });

  test('HTTP eligibility belongs to the selected exact profile', () async {
    final denied = await _setup('http-call');
    final result = await _invoke(denied.executor, denied.artifact);
    expect(result.error?.category, PluginErrorCategory.protocolViolation);
    final enabled = await _setup('http-call', http: true);
    final caught = await _invoke(enabled.executor, enabled.artifact);
    expect(caught.isSuccess, isTrue);
    expect(caught.result, {
      'sections': <Object?>[],
      'sorts': <Object?>[],
      'failure': 'http.denied',
    });
  });

  test(
    'late HTTP collaborator settlement cannot reply or add diagnostics after cancellation',
    () async {
      final session = _ControlledHostSession()..httpAnswer = Completer<PluginHttpOutcome>();
      final setup = await _setup(
        'http-call',
        http: true,
        hostCapabilities: _ControlledHost(session),
      );
      final cancellation = PluginCancellationController();
      final pending = _invoke(
        setup.executor,
        setup.artifact,
        cancellation: cancellation.token,
        hardDeadline: const Duration(seconds: 5),
      );
      await session.httpStarted.future;
      cancellation.cancel();
      final result = await pending;
      session.httpAnswer!.completeError(StateError('private late HTTP detail'));
      await Future<void>.delayed(Duration.zero);
      expect(result.error?.code, 'invocation.cancelled');
      expect(session.captured, ['invocation.cancelled']);
    },
  );

  test('storage and HTTP share the same sixteen pending native calls', () async {
    final port = ReceivePort();
    final events = StreamIterator<Object?>(port);
    final context = PluginWorkerContext(
      request: const _DirectRequest(),
      deadlineEpochMicroseconds: DateTime.now().microsecondsSinceEpoch + 1000000,
      supervisorPort: port.sendPort,
      allowedOperations: {PluginHostOperation.storageGet, PluginHostOperation.httpSend},
      snapshot: PluginWorkerEnvironment(
        PluginHostSnapshot(settings: {}, platform: 'windows', locale: LocaleTag.tryParse('en')!),
        {'storage', 'http'},
      ),
    );
    try {
      expect(await events.moveNext(), isTrue);
      expect(events.current, isA<PluginWorkerReady>());
      for (var index = 0; index < 16; index++) {
        if (index.isEven) {
          context.hostCall('storage.get', {'key': 'key-$index'});
        } else {
          context.hostCall('http.send', {
            'method': 'QUERY',
            'url': 'https://api.example.com/',
            'responseKind': 'bytes',
            'followRedirects': true,
            'query': <Object?>[],
            'defaults': <String, String>{},
            'headers': <String, String>{},
            'timeoutMicros': null,
            'body': {'kind': 'text', 'value': 'payload'},
          });
        }
        expect(await events.moveNext(), isTrue);
        expect(
          events.current,
          index.isEven ? isA<PluginWorkerCall>() : isA<PluginWorkerHttpCall>(),
        );
      }
      context.hostCall('storage.get', {'key': 'over'});
      expect(await events.moveNext(), isTrue);
      expect(events.current, isA<PluginWorkerViolation>());
    } finally {
      context.close();
      await events.cancel();
      port.close();
    }
  });

  test('invalid API params are rejected before scheduling or spawning', () async {
    final setup = await _setup('success');
    var spawned = false;
    final response = await runZoned(
      () => _invoke(
        setup.executor,
        setup.artifact,
        method: 'search',
        params: const {'wrong': true},
      ),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, void Function() launch) {
          spawned = true;
          launch();
        },
      },
    );

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.params_invalid');
    expect(spawned, isFalse);
    expect(setup.scheduler.active, 0);
  });

  test('equal profile IDs from a foreign composition reject before admission or spawn', () async {
    final setup = await _setup('success');
    final host = _DeferredHost();
    final held = (await setup.scheduler.schedule('held')).lease!;
    addTearDown(held.releaseConfirmed);
    var spawned = false;
    final executor = PluginRuntimeExecutor(
      catalog: PluginProfileCatalog(
        apiRegistry: PluginApiRegistry(adapters: const [_FixturePluginApiProfile()]),
        runtimeAdapters: PluginRuntimeAdapterRegistry([_FixtureRuntimeAdapter()]),
      ),
      scheduler: setup.scheduler,
      currentLocale: () => LocaleTag.tryParse('en')!,
      hostCapabilities: host,
    );
    final foreignIdentity = executor.catalog
        .resolve(1, PluginEntryPath.tryParse(setup.artifact.entryPath)!)!
        .identity;
    expect(foreignIdentity.pluginApiVersion, setup.artifact.pluginApiVersion);
    expect(foreignIdentity.runtimeAdapterId, setup.artifact.adapterId);
    expect(foreignIdentity.runtimeProfileId, setup.artifact.runtimeProfileId);
    expect(executor.catalog.owns(setup.artifact.profile), isFalse);

    final response = await runZoned(
      () => _invoke(
        executor,
        setup.artifact,
        method: 'unknownMethod',
        params: Object(),
      ).timeout(const Duration(seconds: 1)),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, void Function() launch) {
          spawned = true;
          launch();
        },
      },
    );

    expect(response.error?.category, PluginErrorCategory.engineFailure);
    expect(response.error?.code, 'adapter.profile_invalid');
    expect(spawned, isFalse);
    expect(setup.scheduler.active, 1);
    expect(setup.scheduler.queued, 0);
    expect(host.started.isCompleted, isFalse);
    held.releaseConfirmed();
    expect(setup.scheduler.active, 0);
  });

  test('two API profiles preserve independent exact bridge identities', () async {
    const firstProfile = _FixturePluginApiProfile(
      runtimeProfileId: 'fixture.profile.one',
    );
    const secondProfile = _FixturePluginApiProfile(
      pluginApiVersion: 2,
      runtimeProfileId: 'fixture.profile.two',
    );
    final api = PluginApiRegistry(
      adapters: const [firstProfile, secondProfile],
    );
    final adapters = PluginRuntimeAdapterRegistry([
      _FixtureRuntimeAdapter(
        runtimeProfileId: firstProfile.runtimeProfileId,
        additionalProfiles: const [(2, 'fixture.profile.two')],
      ),
    ]);
    final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
    final inspector = PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      catalog: catalog,
    );
    final first = await inspector.inspect(_fixturePackage());
    final second = await inspector.inspect(_fixturePackage(pluginApiVersion: 2));
    final scheduler = PluginInvocationScheduler();
    final executor = PluginRuntimeExecutor(
      catalog: catalog,
      scheduler: scheduler,
      currentLocale: () => LocaleTag.tryParse('en')!,
    );

    expect(first, isA<ValidPluginPackage>());
    expect(second, isA<ValidPluginPackage>());
    final firstArtifact = (first as ValidPluginPackage).artifact;
    final secondArtifact = (second as ValidPluginPackage).artifact;
    expect(firstArtifact.runtimeProfileId, firstProfile.runtimeProfileId);
    expect(secondArtifact.runtimeProfileId, secondProfile.runtimeProfileId);
    expect((await _invoke(executor, firstArtifact)).isSuccess, isTrue);
    expect((await _invoke(executor, secondArtifact)).isSuccess, isTrue);
    await _requirePhysicalRelease(scheduler);
    expect(scheduler.active, 0);
  });

  test(
    'linked profile eligibility metadata and entrypoint cannot drift before execution',
    () async {
      final capabilities = <String>{'storage', 'runtime.info'};
      final operations = <PluginHostOperation>{PluginHostOperation.runtimeInfo};
      final adapter = _FixtureRuntimeAdapter();
      final bridge = adapter._bridges.values.single;
      final graphOnlyPort = ReceivePort();
      addTearDown(graphOnlyPort.close);
      bridge.unsendableOwner = graphOnlyPort;
      final catalog = PluginProfileCatalog(
        apiRegistry: PluginApiRegistry(
          adapters: [
            _FixturePluginApiProfile(capabilitySet: capabilities, operationSet: operations),
          ],
        ),
        runtimeAdapters: PluginRuntimeAdapterRegistry([adapter]),
      );
      final inspector = PluginPackageInspector(
        manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
        catalog: catalog,
      );
      final inspected =
          await inspector.inspect(_fixturePackage(source: 'profile-capture')) as ValidPluginPackage;
      capabilities
        ..clear()
        ..add('forged');
      operations
        ..clear()
        ..add(PluginHostOperation.storageSet);
      bridge
        ..identity = PluginRuntimeBridgeIdentity(
          pluginApiVersion: 2,
          runtimeAdapterId: 'substituted',
          runtimeProfileId: 'substituted',
        )
        ..workerEntrypoint = _substitutedWorkerEntrypoint;
      adapter.id = 'substituted';
      adapter.entryExtensions.clear();
      final reinspected =
          await inspector.inspect(_fixturePackage(source: 'profile-capture')) as ValidPluginPackage;
      expect(identical(reinspected.artifact.profile, inspected.artifact.profile), isTrue);
      expect(inspected.artifact.pluginApiVersion, 1);
      expect(inspected.artifact.adapterId, 'd4rt');
      expect(inspected.artifact.runtimeProfileId, 'dev.shinga.plugin-api.v1.d4rt.v1');
      expect(inspected.artifact.profile.capabilities.clear, throwsUnsupportedError);
      expect(inspected.artifact.profile.hostOperations.clear, throwsUnsupportedError);
      final scheduler = PluginInvocationScheduler();
      final executor = PluginRuntimeExecutor(
        catalog: catalog,
        scheduler: scheduler,
        currentLocale: () => LocaleTag.tryParse('en')!,
      );
      final response = await _invoke(
        executor,
        inspected.artifact,
        method: 'getTitle',
        params: 'id',
      );
      expect(response.isSuccess, isTrue, reason: response.error?.code);
      expect(response.result, {
        'version': 1,
        'operations': ['runtime.info'],
        'capabilities': ['storage', 'runtime.info'],
      });
      await _requirePhysicalRelease(scheduler);
    },
  );

  test(
    'real typed worker preserves exact10000 payload nodes and scalar32 without reserves',
    () async {
      final setup = await _setup('transport-echo');
      final nodes = <String, Object?>{
        'nodes': [
          for (var group = 0; group < 9; group++) List<Object?>.filled(1000, 0),
          List<Object?>.filled(988, 0),
        ],
      }; // Root + outer list + ten lists +9988 scalars =10000.
      final depth = <String, Object?>{'nodes': jsonDecode('${'[' * 31}true${']' * 31}')};
      for (final params in [nodes, depth]) {
        final response = await _invoke(
          setup.executor,
          setup.artifact,
          method: 'getTitle',
          params: params,
        );
        expect(response.isSuccess, isTrue, reason: response.error?.code);
        expect(response.result, params);
        expect(() => (response.result! as Map<String, Object?>).clear(), throwsUnsupportedError);
        await _requirePhysicalRelease(setup.scheduler);
      }
    },
  );

  test('one-over transport payloads reject before host scheduling or spawn', () async {
    final host = _DeferredHost();
    final setup = await _setup('transport-echo', hostCapabilities: host);
    var spawned = false;
    for (final params in <Object?>[
      {
        'nodes': [
          for (var group = 0; group < 9; group++) List<Object?>.filled(1000, 0),
          List<Object?>.filled(989, 0),
        ],
      },
      {'nodes': jsonDecode('${'[' * 32}true${']' * 32}')},
      {'nodes': () {}},
    ]) {
      final response = await runZoned(
        () => _invoke(setup.executor, setup.artifact, method: 'getTitle', params: params),
        zoneValues: {
          #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, void Function() launch) {
            spawned = true;
            launch();
          },
        },
      );
      expect(response.error?.category, PluginErrorCategory.protocolViolation);
      expect(response.error?.code, 'invocation.request_invalid');
      expect(setup.scheduler.active, 0);
      expect(setup.scheduler.queued, 0);
      expect(host.started.isCompleted, isFalse);
      expect(spawned, isFalse);
    }
  });

  test('queued input aliases cannot mutate the actual worker start or returned terminal', () async {
    final setup = await _setup('transport-echo');
    final held = (await setup.scheduler.schedule('held')).lease!;
    addTearDown(held.releaseConfirmed);
    final child = <Object?>['admitted'];
    final params = <String, Object?>{'child': child};
    final pending = runZoned(
      () => _invoke(setup.executor, setup.artifact, method: 'getTitle', params: params),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart start, void Function() launch) {
          expect(start.request.params, {
            'child': ['admitted'],
          });
          expect(start.allowedOperations, contains(PluginHostOperation.storageGet));
          expect(start.allowedOperations.clear, throwsUnsupportedError);
          launch();
        },
      },
    );
    expect(setup.scheduler.queued, 1);
    child[0] = 'late';
    params.clear();
    held.releaseConfirmed();
    final response = await pending;
    expect(response.result, {
      'child': ['admitted'],
    });
    expect(
      () => ((response.result! as Map<String, Object?>)['child']! as List<Object?>).clear(),
      throwsUnsupportedError,
    );
    await _requirePhysicalRelease(setup.scheduler);
  });

  test(
    'foreign terminal identity and obsolete map messages cannot complete an invocation',
    () async {
      final setup = await _setup('never');
      for (final fixture in <(Object, String)>[
        (
          PluginWorkerTerminal(
            'foreign',
            PluginInvocationResponse.success(const {
              'sections': <Object?>[],
              'sorts': <Object?>[],
            }),
          ),
          'host_call.identity_invalid',
        ),
        (
          {
            'version': 1,
            'result': {'sections': <Object?>[], 'sorts': <Object?>[]},
          },
          'worker.message_invalid',
        ),
      ]) {
        final response = await runZoned(
          () => _invoke(setup.executor, setup.artifact),
          zoneValues: {
            #pluginRuntimeWorkerSpawner: (PluginWorkerStart start, void Function() _) {
              start.supervisorPort.send(fixture.$1);
            },
          },
        );
        expect(response.error?.category, PluginErrorCategory.protocolViolation);
        expect(response.error?.code, fixture.$2);
        expect(setup.scheduler.active, 0);
      }
    },
  );

  test('typed terminal failure cannot be overwritten by a later success', () async {
    final setup = await _setup('never');
    final response = await runZoned(
      () => _invoke(setup.executor, setup.artifact),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart start, void Function() _) {
          start.supervisorPort
            ..send(
              PluginWorkerTerminal(
                start.request.invocationId,
                PluginInvocationResponse.failure(
                  PluginError(
                    category: PluginErrorCategory.pluginException,
                    code: 'fixture.first_failure',
                  ),
                ),
              ),
            )
            ..send(
              PluginWorkerTerminal(
                start.request.invocationId,
                PluginInvocationResponse.success(const {
                  'sections': <Object?>[],
                  'sorts': <Object?>[],
                }),
              ),
            );
        },
      },
    );
    expect(response.isSuccess, isFalse);
    expect(response.error?.category, PluginErrorCategory.pluginException);
    expect(response.error?.code, 'fixture.first_failure');
    expect(setup.scheduler.active, 0);
  });

  test('real worker returns a validated result and releases physical capacity', () async {
    final setup = await _setup('success');

    final response = await _invoke(setup.executor, setup.artifact);

    expect(response.isSuccess, isTrue);
    expect(response.result, {
      'sections': <Object?>[],
      'sorts': <Object?>[],
    });
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('passes pre-admission canonical params through the worker request', () async {
    final setup = await _setup('validate-params');
    final params = <String, Object?>{
      'values': <String, Object?>{
        'language': <String, Object?>{'kind': 'text', 'value': 'en'},
      },
    };

    final response = await _invoke(
      setup.executor,
      setup.artifact,
      method: 'search',
      params: params,
    );

    expect(response.isSuccess, isTrue);
    expect(response.result, {'items': <Object?>[]});
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('malformed worker success becomes api.result_invalid after cleanup', () async {
    final setup = await _setup('malformed-result');

    final response = await _invoke(setup.executor, setup.artifact);

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.result_invalid');
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('adapter payload failure never starts a worker', () async {
    final setup = await _setup('payload-error');
    var spawned = false;
    final response = await runZoned(
      () => _invoke(setup.executor, setup.artifact),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, void Function() launch) {
          spawned = true;
          launch();
        },
      },
    );
    expect(response.error?.category, PluginErrorCategory.engineFailure);
    expect(response.error?.code, 'adapter.payload_invalid');
    expect(setup.scheduler.active, 0);
    expect(spawned, isFalse);
  });

  test('cancellation claims one terminal outcome and leaves no active worker', () async {
    final setup = await _setup('success');
    final cancellation = PluginCancellationController()..cancel();

    final response = await _invoke(
      setup.executor,
      setup.artifact,
      cancellation: cancellation.token,
    );

    expect(response.error?.code, 'invocation.cancelled');
    expect(setup.scheduler.active, 0);
  });

  test('cancellation before a delayed spawn prevents physical worker creation', () async {
    final setup = await _setup('success');
    final cancellation = PluginCancellationController();
    void Function()? delayedSpawn;
    final pending = runZoned(
      () => _invoke(
        setup.executor,
        setup.artifact,
        cancellation: cancellation.token,
      ),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, void Function() launch) {
          delayedSpawn = launch;
        },
      },
    );
    while (delayedSpawn == null) {
      await Future<void>.delayed(Duration.zero);
    }

    cancellation.cancel();
    final response = await pending;
    delayedSpawn!();

    expect(response.error?.code, 'invocation.cancelled');
    await Future<void>.delayed(Duration.zero);
    expect(setup.scheduler.active, 0);
  });

  test(
    'cancellation completes promptly during pending preparation and forbids late launch',
    () async {
      final host = _DeferredHost();
      final setup = await _setup('success', hostCapabilities: host);
      final cancellation = PluginCancellationController();
      var launches = 0;
      final pending = runZoned(
        () => _invoke(setup.executor, setup.artifact, cancellation: cancellation.token),
        zoneValues: {
          #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, void Function() launch) {
            launches++;
            launch();
          },
        },
      );
      await host.started.future.timeout(const Duration(seconds: 3));
      cancellation.cancel();
      final response = await pending.timeout(const Duration(milliseconds: 250));
      expect(response.error?.code, 'invocation.cancelled');
      expect(host.token!.isCancelled, isTrue);
      expect(setup.scheduler.active, 0);
      host.prepared.complete(_ControlledHostSession());
      await Future<void>.delayed(Duration.zero);
      expect(launches, 0);
      expect(setup.scheduler.active, 0);
    },
  );

  test('deadline completes without waiting for preparation and ignores late rejection', () async {
    final host = _DeferredHost();
    final setup = await _setup('success', hostCapabilities: host);
    final pending = _invoke(
      setup.executor,
      setup.artifact,
      hardDeadline: const Duration(milliseconds: 40),
    );
    await host.started.future.timeout(const Duration(seconds: 3));
    final response = await pending.timeout(const Duration(milliseconds: 500));
    expect(response.error?.code, 'invocation.hard_timeout');
    expect(host.token!.isCancelled, isTrue);
    expect(setup.scheduler.active, 0);
    host.prepared.completeError(StateError('late preparation rejection'));
    await Future<void>.delayed(Duration.zero);
    expect(setup.scheduler.active, 0);
  });

  test('actual spawn rejection settles the physical permit exactly once', () async {
    final setup = await _setup('spawn-error');
    final response = await _invoke(setup.executor, setup.artifact);
    expect(response.error?.code, 'worker.failure');
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.quarantined, 0);
  });

  test(
    'actual late spawn success or rejection cannot replace cancellation or release the next lease',
    () async {
      for (final mode in ['never', 'spawn-error']) {
        final setup = await _setup(mode);
        final cancellation = PluginCancellationController();
        Future<void>? settled;
        Future<PluginScheduleDecision>? next;
        final pending = runZoned(
          () => _invoke(setup.executor, setup.artifact, cancellation: cancellation.token),
          zoneValues: {
            #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, Future<void>? Function() launch) {
              settled = launch();
              // A non-null future means the real Isolate.spawn has started.
              expect(settled, isNotNull, reason: mode);
              cancellation.cancel();
              expect(setup.scheduler.active, 1, reason: mode);
              next = setup.scheduler.schedule('next-physical-owner');
              expect(setup.scheduler.queued, 1, reason: mode);
            },
          },
        );
        final response = await pending.timeout(const Duration(seconds: 3));
        expect(response.error?.code, 'invocation.cancelled', reason: mode);
        await settled!.timeout(const Duration(seconds: 3));
        final lease = (await next!.timeout(const Duration(seconds: 3))).lease!;
        try {
          await Future<void>.delayed(Duration.zero);
          expect(setup.scheduler.active, 1, reason: mode);
          expect(setup.scheduler.quarantined, 0, reason: mode);
        } finally {
          lease.releaseConfirmed();
        }
        expect(setup.scheduler.active, 0, reason: mode);
      }
    },
  );

  test('launcher rejection after starting cannot release an unconfirmed worker', () async {
    final setup = await _setup('never');
    Future<void>? settled;
    Future<PluginScheduleDecision>? next;
    final response = await runZoned(
      () => _invoke(setup.executor, setup.artifact),
      zoneValues: {
        #pluginRuntimeWorkerSpawner: (PluginWorkerStart _, Future<void>? Function() launch) {
          settled = launch();
          expect(settled, isNotNull);
          next = setup.scheduler.schedule('next-physical-owner');
          expect(setup.scheduler.active, 1);
          expect(setup.scheduler.queued, 1);
          throw StateError('launcher rejected after physical start');
        },
      },
    );
    expect(response.error?.code, 'worker.failure');
    await settled!.timeout(const Duration(seconds: 3));
    final lease = (await next!.timeout(const Duration(seconds: 3))).lease!;
    try {
      await Future<void>.delayed(Duration.zero);
      expect(setup.scheduler.active, 1);
    } finally {
      lease.releaseConfirmed();
    }
    expect(setup.scheduler.active, 0);
  });

  test('native blocking work quarantines until confirmed exit then restores capacity', () async {
    final session = _ControlledHostSession();
    final setup = await _setup('native-sleep', hostCapabilities: _ControlledHost(session));
    final cancellation = PluginCancellationController();
    final pending = _invoke(
      setup.executor,
      setup.artifact,
      cancellation: cancellation.token,
      hardDeadline: const Duration(seconds: 5),
    );
    await session.sleepStarted.future.timeout(const Duration(seconds: 3));
    cancellation.cancel();
    final response = await pending.timeout(const Duration(milliseconds: 250));
    expect(response.error?.code, 'invocation.cancelled');
    expect(setup.scheduler.active, 1);
    final next = setup.scheduler.schedule('next-physical-owner');
    expect(setup.scheduler.queued, 1);
    var reused = false;
    unawaited(next.then((_) => reused = true));
    await Future<void>.delayed(
      PluginRuntimeLimits.terminalCleanupTimeout + const Duration(milliseconds: 40),
    );
    expect(setup.scheduler.quarantined, 1);
    expect(reused, isFalse);
    expect(setup.scheduler.active, 1);
    final lease = (await next.timeout(const Duration(seconds: 3))).lease!;
    try {
      expect(setup.scheduler.quarantined, 0);
      await Future<void>.delayed(Duration.zero);
      expect(setup.scheduler.active, 1);
    } finally {
      lease.releaseConfirmed();
    }
    expect(setup.scheduler.active, 0);
  });

  test('queue time does not consume the admitted worker deadline', () async {
    final setup = await _setup('success');
    final blocker = (await setup.scheduler.schedule('blocker')).lease!;
    final pending = _invoke(
      setup.executor,
      setup.artifact,
      hardDeadline: const Duration(milliseconds: 30),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));
    blocker.releaseConfirmed();

    final response = await pending;

    expect(response.isSuccess, isTrue);
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('hard timeout claims once and releases only after worker exit', () async {
    final setup = await _setup('never');

    final response = await _invoke(
      setup.executor,
      setup.artifact,
      hardDeadline: const Duration(milliseconds: 30),
    );

    expect(response.error?.category, PluginErrorCategory.timeout);
    expect(response.error?.code, 'invocation.hard_timeout');
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
    expect(setup.scheduler.quarantined, 0);
  });

  test('worker snapshot does not expose mutable nested setting values', () {
    final port = ReceivePort();
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Tags'});
    final input = <String>['red'];
    final setting = MultiSelectPluginSettingDefinition(
      id: 'tags',
      label: label,
      required: false,
      defaultValue: null,
      options: [
        PluginSettingOption(value: 'red', label: label),
        PluginSettingOption(value: 'blue', label: label),
      ],
    );
    final settings = {'tags': PluginSettingSnapshot(setting, input)};
    final capabilities = <String>{'settings.read'};
    final grants = <PluginHostOperation>{
      PluginHostOperation.settingsGet,
      PluginHostOperation.runtimeInfo,
    };
    final context = PluginWorkerContext(
      request: const _DirectRequest(),
      deadlineEpochMicroseconds: DateTime.now().microsecondsSinceEpoch + 1000000,
      supervisorPort: port.sendPort,
      allowedOperations: grants,
      snapshot: PluginWorkerEnvironment(
        PluginHostSnapshot(
          settings: settings,
          locale: LocaleTag.tryParse('en')!,
          platform: 'windows',
        ),
        capabilities,
      ),
    );
    addTearDown(() {
      context.close();
      port.close();
    });

    input.add('blue');
    settings.clear();
    capabilities
      ..clear()
      ..add('not-authorized');
    grants.clear();
    final result = context.hostCall('settings.get', {'id': 'tags', 'type': 'List<String>'});
    final tags = (result! as Map<Object?, Object?>)['value']! as List<Object?>;

    expect(() => tags.add('blue'), throwsUnsupportedError);
    expect(context.hostCall('settings.get', {'id': 'tags', 'type': 'List<String>'}), {
      'value': ['red'],
    });
    final payload = _SettingReadPayload();
    expect(context.hostCall('settings.get', payload), {
      'value': ['red'],
    });
    expect((payload.idReads, payload.typeReads), (1, 1));
    expect(
      context.snapshot.host.settings.clear,
      throwsUnsupportedError,
    );
    expect(() => context.snapshot.capabilities.add('storage'), throwsUnsupportedError);
    expect(context.hostCall('runtime.info', null), {
      'platform': 'windows',
      'locale': 'en',
      'capabilities': ['settings.read'],
    });
  });

  test(
    'native worker rejects operation aliases instead of dispatching a granted operation',
    () async {
      final port = ReceivePort();
      final events = StreamIterator<Object?>(port);
      final context = PluginWorkerContext(
        request: const _DirectRequest(),
        deadlineEpochMicroseconds: DateTime.now().microsecondsSinceEpoch + 1000000,
        supervisorPort: port.sendPort,
        allowedOperations: const {PluginHostOperation.runtimeInfo},
        snapshot: PluginWorkerEnvironment(
          PluginHostSnapshot(
            settings: const {},
            platform: 'windows',
            locale: LocaleTag.tryParse('en')!,
          ),
          const {'runtime.info'},
        ),
      );
      addTearDown(() async {
        context.close();
        await events.cancel();
        port.close();
      });
      expect(await events.moveNext(), isTrue);
      expect(
        events.current,
        isA<PluginWorkerReady>()
            .having(
              (event) => event.invocationId,
              'invocationId',
              const _DirectRequest().invocationId,
            )
            .having((event) => event.replyPort, 'replyPort', isA<SendPort>()),
      );
      expect(context.hostCall('runtime.info', null), {
        'platform': 'windows',
        'locale': 'en',
        'capabilities': ['runtime.info'],
      });
      for (final spelling in [
        'runtimeInfo',
        'PluginHostOperation.runtimeInfo',
        'runtime.Info',
        'runtime.info ',
        'future',
      ]) {
        context.hostCall(spelling, null);
        expect(await events.moveNext(), isTrue);
        expect(
          events.current,
          isA<PluginWorkerViolation>()
              .having(
                (event) => event.invocationId,
                'invocationId',
                const _DirectRequest().invocationId,
              )
              .having((event) => event.code, 'code', 'host_call.protocol_invalid'),
          reason: spelling,
        );
      }
    },
  );

  test('host normalizes six declarations to four generic value categories', () {
    final manifest = const PluginManifestParser()
        .parse(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.shinga.setting-types',
            'name': 'Setting types',
            'version': '1.0.0',
            'pluginApiVersion': 1,
            'entry': 'index.dart',
            'settings': [
              for (final (id, type) in [
                ('text', 'text'),
                ('secret', 'secret'),
                ('flag', 'boolean'),
                ('count', 'num'),
                ('select', 'select'),
                ('tags', 'multiSelect'),
              ])
                {
                  'id': id,
                  'type': type,
                  'label': {'en': id},
                  if (type == 'select' || type == 'multiSelect')
                    'options': [
                      {
                        'value': 'red',
                        'label': {'en': 'Red'},
                      },
                      {
                        'value': 'blue',
                        'label': {'en': 'Blue'},
                      },
                    ],
                },
            ],
          }),
        )
        .manifest!;
    final values = <String, Object>{
      'text': '',
      'secret': '',
      'flag': false,
      'count': 1.5,
      'select': 'blue',
      'tags': <String>['blue', 'red'],
    };
    final categories = {
      'text': PluginSettingValueKind.string,
      'secret': PluginSettingValueKind.string,
      'flag': PluginSettingValueKind.boolean,
      'count': PluginSettingValueKind.number,
      'select': PluginSettingValueKind.string,
      'tags': PluginSettingValueKind.strings,
    };
    final types = {
      'text': 'String',
      'secret': 'String',
      'flag': 'bool',
      'count': 'num',
      'select': 'String',
      'tags': 'List<String>',
    };
    final settings = <String, PluginSettingSnapshot>{};
    for (final definition in manifest.settings) {
      final entry = PluginSettingSnapshot(definition, values[definition.id]);
      expect(entry.valueKind, categories[definition.id], reason: definition.id);
      settings[definition.id] = entry;
      settings['unset-${definition.id}'] = PluginSettingSnapshot(definition, null);
    }
    final port = ReceivePort();
    final context = PluginWorkerContext(
      request: const _DirectRequest(),
      deadlineEpochMicroseconds: 0,
      supervisorPort: port.sendPort,
      allowedOperations: const {PluginHostOperation.settingsGet},
      snapshot: PluginWorkerEnvironment(
        PluginHostSnapshot(
          settings: settings,
          platform: 'windows',
          locale: LocaleTag.tryParse('en')!,
        ),
        const {'settings.read'},
      ),
    );
    addTearDown(() {
      context.close();
      port.close();
    });
    for (final id in values.keys) {
      for (final type in ['String', 'bool', 'num', 'List<String>', 'int', 'unsupported']) {
        final matches = type == types[id];
        expect(
          context.hostCall('settings.get', {'id': id, 'type': type}),
          matches ? {'value': values[id]} : {'code': 'settings.invalid_type'},
          reason: '$id/$type',
        );
        expect(
          context.hostCall('settings.get', {'id': 'unset-$id', 'type': type}),
          matches ? {'value': null} : {'code': 'settings.invalid_type'},
          reason: 'unset-$id/$type',
        );
        expect(context.hostCall('settings.get', {'id': 'unknown', 'type': type}), {
          'code': 'settings.unknown_id',
        }, reason: 'unknown/$type');
      }
    }
  });

  test('snapshot capture reads accessor values once and rejects inconsistent cardinality', () {
    final label = LocalizedText({LocaleTag.tryParse('en')!: 'Tags'});
    final definition = MultiSelectPluginSettingDefinition(
      id: 'tags',
      label: label,
      required: false,
      defaultValue: null,
      options: [
        PluginSettingOption(value: 'red', label: label),
        PluginSettingOption(value: 'blue', label: label),
      ],
    );
    final first = PluginSettingSnapshot(definition, ['red']);
    final replacement = PluginSettingSnapshot(definition, ['blue']);
    final source = _SnapshotMap({'tags': first});
    source.onRead = () => source.backing['tags'] = replacement;
    PluginHostSnapshot capture(Map<String, PluginSettingSnapshot> settings) => PluginHostSnapshot(
      settings: settings,
      platform: 'windows',
      locale: LocaleTag.tryParse('en')!,
    );
    final captured = capture(source);
    expect(source.reads, 1);
    expect(captured.settings['tags']!.value, ['red']);
    for (final (length, keys) in [
      (0, ['tags']),
      (2, ['tags']),
      (1, <String>[]),
      (2, ['tags', 'tags']),
    ]) {
      expect(
        () => capture(_SnapshotMap({'tags': first}, cardinality: length, keys: keys)),
        throwsArgumentError,
        reason: '$length/$keys',
      );
    }
    expect(() => capture(_SnapshotMap({'tags': first}, changedLength: 2)), throwsArgumentError);
    for (final (length, items) in [
      (0, ['red']),
      (2, ['red']),
      (1, <String>[]),
    ]) {
      expect(
        () => PluginSettingSnapshot(definition, _SnapshotList(items, length)),
        throwsArgumentError,
        reason: '$length/$items',
      );
    }
    expect(
      () => PluginSettingSnapshot(definition, _SnapshotList(['red'], 1, changedLength: 2)),
      throwsArgumentError,
    );
    for (final (length, items) in [
      (0, ['settings.read']),
      (2, ['settings.read']),
      (1, <String>[]),
      (2, ['settings.read', 'settings.read']),
    ]) {
      expect(
        () => PluginWorkerEnvironment(captured, _SnapshotSet(items, length)),
        throwsArgumentError,
        reason: '$length/$items',
      );
    }
    expect(
      () => PluginWorkerEnvironment(captured, _SnapshotSet(['settings.read'], 1, changedLength: 2)),
      throwsArgumentError,
    );
    final input = ['blue', 'red'];
    final owned = PluginSettingSnapshot(definition, _SnapshotList(input, 2));
    input.clear();
    expect(owned.value, ['blue', 'red']);
    expect(() => (owned.value! as List<String>).clear(), throwsUnsupportedError);
  });

  test('unknown native host operation is a terminal protocol violation', () async {
    final setup = await _setup('unknown-host-call');

    final response = await _invoke(setup.executor, setup.artifact);

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'host_call.protocol_invalid');
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });
  test('forged local identity and malformed native calls never dispatch to host', () async {
    for (final mode in ['forged-settings', 'bad-runtime-shape', 'bad-storage-batch']) {
      final session = _ControlledHostSession();
      final setup = await _setup(mode, hostCapabilities: _ControlledHost(session));
      final response = await _invoke(setup.executor, setup.artifact);
      expect(response.error?.code, 'host_call.protocol_invalid', reason: mode);
      expect(session.calls, 0);
      await _requirePhysicalRelease(setup.scheduler);
      expect(setup.scheduler.active, 0);
    }
  });

  test('second worker reply endpoint cannot replace the registered port', () async {
    final session = _ControlledHostSession();
    final setup = await _setup(
      'substituted-reply-port',
      hostCapabilities: _ControlledHost(session),
    );
    final response = await _invoke(setup.executor, setup.artifact);
    expect(response.error?.code, 'host_call.protocol_invalid');
    expect(session.calls, 0);
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('supervisor drops forged oversized or unsupported logs without dispatch', () async {
    for (final mode in ['forged-oversized-log', 'forged-invalid-log-level']) {
      final session = _ControlledHostSession();
      final setup = await _setup(mode, hostCapabilities: _ControlledHost(session));
      final response = await _invoke(setup.executor, setup.artifact);

      expect(response.isSuccess, isTrue, reason: response.error?.code);
      expect(session.logs, 0, reason: mode);
      expect(session.droppedLogs, 1, reason: mode);
      await _requirePhysicalRelease(setup.scheduler);
      expect(setup.scheduler.active, 0);
    }
  });

  test('oversized native host message is rejected before dispatch', () async {
    final setup = await _setup('oversized-host-call');

    final response = await _invoke(setup.executor, setup.artifact);

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'host_call.payload_invalid');
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('overlapping invocations match reversed host replies by their own call IDs', () async {
    final session = _ControlledHostSession();
    final setup = await _setup(
      'parallel-host',
      hostCapabilities: _ControlledHost(session),
      maxConcurrent: 2,
    );
    final first = _invoke(setup.executor, setup.artifact, invocationId: 'first-invocation');
    final second = _invoke(setup.executor, setup.artifact, invocationId: 'second-invocation');
    await session.untilCalls(4);

    session
      ..answer('second-invocation-second', 'second')
      ..answer('first-invocation-second', 'second')
      ..answer('second-invocation-first', 'first')
      ..answer('first-invocation-first', 'first');

    expect((await first).isSuccess, isTrue);
    expect((await second).isSuccess, isTrue);
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('257th request fails closed without dispatching it to the host', () async {
    final session = _ControlledHostSession();
    final setup = await _setup('host-call-total-limit', hostCapabilities: _ControlledHost(session));

    final response = await _invoke(setup.executor, setup.artifact);

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'host_call.protocol_invalid');
    expect(session.calls, 256);
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('late host completion after hard timeout never revives terminated worker', () async {
    final session = _ControlledHostSession();
    final setup = await _setup('late-host', hostCapabilities: _ControlledHost(session));
    final pending = _invoke(
      setup.executor,
      setup.artifact,
      hardDeadline: const Duration(milliseconds: 500),
    );
    await session.untilCalls(1);

    final response = await pending;
    expect(session.callToken!.isCancelled, isTrue);
    session.answer('late', 'stale');
    await Future<void>.delayed(Duration.zero);

    expect(response.error?.code, 'invocation.hard_timeout');
    expect(session.captured, ['invocation.hard_timeout']);
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test(
    'cancellation during actual worker host work propagates once without awaiting the host',
    () async {
      final session = _ControlledHostSession();
      final setup = await _setup('late-host', hostCapabilities: _ControlledHost(session));
      final cancellation = PluginCancellationController();
      final pending = _invoke(setup.executor, setup.artifact, cancellation: cancellation.token);
      await session.untilCalls(1);
      var cancellations = 0;
      final registration = session.callToken!.register(() => cancellations++);
      cancellation.cancel();
      final response = await pending.timeout(const Duration(milliseconds: 250));
      expect(response.error?.code, 'invocation.cancelled');
      expect(session.callToken!.isCancelled, isTrue);
      expect(cancellations, 1);
      await _requirePhysicalRelease(setup.scheduler);
      session._waiting['late']!.completeError(StateError('actual late host rejection'));
      await Future<void>.delayed(Duration.zero);
      expect(session.captured, ['invocation.cancelled']);
      expect(cancellations, 1);
      registration.unregister();
    },
  );

  test(
    'pending host cancellation or deadline suppresses actual endpoint delivery for every late settlement',
    () async {
      // Substitute only the worker endpoint: keeping it open makes a wrongly sent
      // reply observable even after logical termination, unlike a killed worker.
      for (final deadline in [false, true]) {
        for (final late in ['success', 'failure', 'rejection']) {
          final session = _ControlledHostSession();
          final setup = await _setup('never', hostCapabilities: _ControlledHost(session));
          final cancellation = PluginCancellationController();
          final replies = <Object?>[];
          final endpoint = ReceivePort();
          final subscription = endpoint.listen(replies.add);
          try {
            final pending = runZoned(
              () => _invoke(
                setup.executor,
                setup.artifact,
                cancellation: cancellation.token,
                hardDeadline: deadline
                    ? const Duration(milliseconds: 40)
                    : const Duration(seconds: 2),
              ),
              zoneValues: {
                #pluginRuntimeWorkerSpawner: (PluginWorkerStart start, void Function() launch) {
                  start.supervisorPort
                    ..send(PluginWorkerReady(start.request.invocationId, endpoint.sendPort))
                    ..send(
                      PluginWorkerCall(
                        start.request.invocationId,
                        1,
                        PluginStorageCommand.get('late'),
                      ),
                    );
                },
              },
            );
            await session.untilCalls(1);
            expect(session.callToken!.isCancelled, isFalse);
            var cancellations = 0;
            final registration = session.callToken!.register(() => cancellations++);
            if (!deadline) cancellation.cancel();
            final response = await pending.timeout(const Duration(milliseconds: 500));
            final code = deadline ? 'invocation.hard_timeout' : 'invocation.cancelled';
            expect(response.error?.code, code);
            expect(session.callToken!.isCancelled, isTrue);
            expect(cancellations, 1);
            expect(setup.scheduler.active, 0);
            switch (late) {
              case 'success':
                session.answer('late', 'stale');
              case 'failure':
                session._waiting['late']!.complete(
                  const PluginStorageFailure(PluginStorageFailureCode.quotaExceeded),
                );
              case 'rejection':
                session._waiting['late']!.completeError(StateError('late host rejection'));
            }
            await Future<void>.delayed(Duration.zero);
            expect(replies, isEmpty, reason: '$deadline/$late');
            expect(session.captured, [code], reason: '$deadline/$late');
            expect(session.calls, 1);
            expect(cancellations, 1);
            registration.unregister();
          } finally {
            endpoint.close();
            await subscription.cancel();
            cancellation.cancel();
          }
        }
      }
    },
  );

  test('cross-invocation and nonpositive call IDs fail closed', () async {
    final setup = await _setup('never');
    Future<PluginInvocationResponse> inject(String identity, int callId) => runZoned(
      () => _invoke(setup.executor, setup.artifact, invocationId: 'first'),
      zoneValues: {
        #pluginRuntimeWorkerSpawner:
            (
              PluginWorkerStart message,
              void Function() launch,
            ) {
              message.supervisorPort.send(
                PluginWorkerCall(
                  identity,
                  callId,
                  PluginStorageCommand.get('private'),
                ),
              );
              launch();
            },
      },
    );

    expect((await inject('second', 1)).error?.code, 'host_call.identity_invalid');
    expect((await inject('first', 0)).error?.code, 'host_call.protocol_invalid');
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
  });

  test('replayed call after worker ready cannot dispatch a second storage request', () async {
    final session = _ControlledHostSession();
    final setup = await _setup('replay-pending', hostCapabilities: _ControlledHost(session));
    SendPort? supervisorPort;
    final pending = runZoned(
      () => _invoke(setup.executor, setup.artifact, invocationId: 'replay-invocation'),
      zoneValues: {
        #pluginRuntimeWorkerSpawner:
            (
              PluginWorkerStart message,
              void Function() launch,
            ) {
              supervisorPort = message.supervisorPort;
              launch();
            },
      },
    );
    await session.untilCalls(1);
    supervisorPort!.send(
      PluginWorkerCall(
        'replay-invocation',
        1,
        PluginStorageCommand.get('replay'),
      ),
    );
    final response = await pending;

    expect(response.error?.code, 'host_call.protocol_invalid');
    expect(session.calls, 1);
    await _requirePhysicalRelease(setup.scheduler);
    expect(setup.scheduler.active, 0);
    session.answer('replay', 'late');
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

  test('unsafe filesystem entry names yield safe inspection diagnostics', () async {
    final root = await Directory.systemTemp.createTemp('plugin-inspection-path-');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/manifest.json').writeAsString(_fixtureManifest());
    await File('${root.path}/index.dart').writeAsString('success');
    await Link('${root.path}/private:name').create('${root.path}/index.dart');
    final result = await _fixtureComposition().inspector.inspect(
      DirectoryPluginPackageReader(root),
    );
    expect(result, isA<InvalidPluginPackage>());
    final diagnostic = result.diagnostics.single as PackageDiagnostic;
    expect(diagnostic.code, 'plugin.package.link_forbidden');
    expect(diagnostic.relativePath, '.');
    expect(diagnostic.message, 'Plugin packages may contain only regular files.');
  }, skip: Platform.isWindows ? 'Requires POSIX names and unprivileged links.' : false);

  test('artifact owns one immutable author entry snapshot', () async {
    final composition = _fixtureComposition();
    final source = utf8.encode('success');
    final reader = _BorrowedEntryReader(_fixturePackage(), source);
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

// An existing reader boundary may return caller-owned bytes. Artifact minting,
// unlike ephemeral preflight, must isolate its longer lifetime from that alias.
final class _BorrowedEntryReader implements PluginPackageReader {
  _BorrowedEntryReader(this.delegate, this.entry);

  final PluginPackageReader delegate;
  final List<int> entry;

  @override
  Future<List<PluginPackageEntry>> listEntries({required int maxEntries}) =>
      delegate.listEntries(maxEntries: maxEntries);

  @override
  Future<List<int>> readBytes(String relativePath, {required int maxBytes}) {
    if (relativePath != 'index.dart') return delegate.readBytes(relativePath, maxBytes: maxBytes);
    if (entry.length > maxBytes) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.tooLarge,
        relativePath: relativePath,
        maxBytes: maxBytes,
      );
    }
    return Future.value(entry);
  }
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
  PluginHostCapabilities? hostCapabilities,
  int maxConcurrent = 1,
  bool http = false,
}) async {
  final composition = _fixtureComposition(http: http);
  final inspected = await composition.inspector.inspect(_fixturePackage(source: mode));
  final scheduler = PluginInvocationScheduler(maxConcurrent: maxConcurrent);
  return (
    executor: PluginRuntimeExecutor(
      catalog: composition.catalog,
      scheduler: scheduler,
      currentLocale: () => LocaleTag.tryParse('en')!,
      hostCapabilities: hostCapabilities,
    ),
    artifact: (inspected as ValidPluginPackage).artifact,
    scheduler: scheduler,
  );
}

({
  PluginPackageInspector inspector,
  PluginProfileCatalog catalog,
})
_fixtureComposition({bool http = false}) {
  final profile = http
      ? _FixturePluginApiProfile(
          operationSet: {
            ...const _FixturePluginApiProfile().operationSet,
            PluginHostOperation.httpSend,
          },
        )
      : const _FixturePluginApiProfile();
  final api = PluginApiRegistry(
    adapters: [profile],
  );
  final adapters = PluginRuntimeAdapterRegistry([_FixtureRuntimeAdapter()]);
  final catalog = PluginProfileCatalog(apiRegistry: api, runtimeAdapters: adapters);
  return (
    inspector: PluginPackageInspector(
      manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
      catalog: catalog,
    ),
    catalog: catalog,
  );
}

MemoryPluginPackageReader _fixturePackage({
  String entry = 'index.dart',
  String source = 'success',
  int pluginApiVersion = 1,
  Map<String, List<int>> extraFiles = const {},
  Set<String> directories = const {},
}) {
  return MemoryPluginPackageReader(
    files: {
      pluginManifestPath: utf8.encode(
        _fixtureManifest(entry: entry, pluginApiVersion: pluginApiVersion),
      ),
      entry: utf8.encode(source),
      ...extraFiles,
    },
    directories: directories,
  );
}

String _fixtureManifest({String entry = 'index.dart', int pluginApiVersion = 1}) {
  return jsonEncode({
    'manifestVersion': 1,
    'id': 'dev.shinga.fixture',
    'name': 'Fixture',
    'version': '1.0.0',
    'pluginApiVersion': pluginApiVersion,
    'entry': entry,
  });
}

final class _FixtureRuntimeAdapter implements PluginRuntimeAdapter {
  _FixtureRuntimeAdapter({
    String runtimeProfileId = 'dev.shinga.plugin-api.v1.d4rt.v1',
    int pluginApiVersion = 1,
    List<(int, String)> additionalProfiles = const [],
  }) : _bridges = {
         for (final profile in [
           (pluginApiVersion, runtimeProfileId),
           ...additionalProfiles,
         ])
           profile: _FixtureRuntimeBridge(profile.$1, profile.$2),
       };

  final Map<(int, String), _FixtureRuntimeBridge> _bridges;

  @override
  String id = 'd4rt';

  @override
  final Set<String> entryExtensions = {'.dart'};

  @override
  PluginRuntimeBridge? bridgeFor(PluginRuntimeBridgeIdentity identity) {
    if (identity.runtimeAdapterId != id) return null;
    return _bridges[(identity.pluginApiVersion, identity.runtimeProfileId)];
  }
}

final class _FixtureRuntimeBridge implements PluginRuntimeBridge {
  _FixtureRuntimeBridge(int pluginApiVersion, String runtimeProfileId)
    : identity = PluginRuntimeBridgeIdentity(
        pluginApiVersion: pluginApiVersion,
        runtimeAdapterId: 'd4rt',
        runtimeProfileId: runtimeProfileId,
      );

  @override
  PluginRuntimeBridgeIdentity identity;

  ReceivePort? unsendableOwner;

  @override
  Future<PluginArtifactBuildResult> inspect(
    PluginPackageReader package,
    PluginManifest manifest,
    PluginApiAdapter apiAdapter,
  ) async {
    final bytes = await package.readBytes(manifest.entry.value, maxBytes: 256 * 1024);
    return PluginArtifactBuildResult.success(bytes);
  }

  @override
  Object? createWorkerPayload(PluginExecutableArtifact artifact) {
    final payload = utf8.decode(artifact.copyEntryBytes());
    if (payload == 'payload-error') throw StateError('fixture payload failure');
    if (payload == 'spawn-error') {
      final port = ReceivePort();
      addTearDown(port.close);
      return port;
    }
    return payload;
  }

  @override
  PluginWorkerEntrypoint workerEntrypoint = _fixtureWorkerEntrypoint;
}

final class _FixturePluginApiProfile implements PluginApiAdapter {
  const _FixturePluginApiProfile({
    this.pluginApiVersion = 1,
    this.runtimeProfileId = 'dev.shinga.plugin-api.v1.d4rt.v1',
    this.capabilitySet = const {},
    this.operationSet = const {
      PluginHostOperation.settingsGet,
      PluginHostOperation.runtimeInfo,
      PluginHostOperation.storageGet,
      PluginHostOperation.storageSet,
      PluginHostOperation.storageRemove,
      PluginHostOperation.storageHas,
      PluginHostOperation.storageBatch,
      PluginHostOperation.loggerWrite,
    },
  });

  final String runtimeProfileId;
  final Set<String> capabilitySet;
  final Set<PluginHostOperation> operationSet;

  @override
  Set<String> get capabilities => capabilitySet;

  @override
  Set<PluginHostOperation> get hostOperations => operationSet;

  @override
  List<String> get methodNames => const [
    'getSearchSchema',
    'search',
    'getTitle',
    'getHome',
    'getInitialReadUrl',
  ];

  @override
  Set<String> get optionalMethodNames => const {'getHome', 'getInitialReadUrl'};

  @override
  final int pluginApiVersion;

  @override
  Set<String> get requiredMethodNames => const {'getSearchSchema', 'search', 'getTitle'};

  @override
  String get trustedSdkUri => 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

  @override
  PluginRuntimeBridgeIdentity? bridgeForRuntime(String runtimeAdapterId) {
    if (runtimeAdapterId != 'd4rt') return null;
    return PluginRuntimeBridgeIdentity(
      pluginApiVersion: pluginApiVersion,
      runtimeAdapterId: runtimeAdapterId,
      runtimeProfileId: runtimeProfileId,
    );
  }

  @override
  Object? validateMethodParams(String method, Object? params) {
    if (!methodNames.contains(method)) throw const PluginApiValidationException();
    // This fixture API deliberately admits opaque values to exercise the shared
    // production transport boundary, independently of SDK schema admission.
    if (method == 'getTitle') return params;
    if (method == 'search') {
      if (params is! Map<Object?, Object?> ||
          !params.containsKey('values') ||
          params.keys.any(
            (key) => key != 'query' && key != 'values' && key != 'sort' && key != 'continuation',
          )) {
        throw const PluginApiValidationException();
      }
    } else if ((method == 'getSearchSchema' || method == 'getHome') && params != null) {
      throw const PluginApiValidationException();
    }
    return (const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxInputBytes,
      hardMaxBytes: PluginProtocolLimits.maxInputBytes,
    )).validateAndCopy(params);
  }

  @override
  Object? validateMethodResult(String method, Object? result) {
    if (result is! Map<Object?, Object?>) throw const PluginApiValidationException();
    if (method == 'search' && !result.containsKey('items')) {
      throw const PluginApiValidationException();
    }
    if (method == 'getSearchSchema' &&
        !result.keys.toSet().containsAll(const {
          'sections',
          'sorts',
        })) {
      throw const PluginApiValidationException();
    }
    return (const BoundedJsonCodec(
      maxBytes: PluginProtocolLimits.maxOutputBytes,
      hardMaxBytes: PluginProtocolLimits.maxOutputBytes,
    )).validateAndCopy(result);
  }
}

Future<PluginInvocationResponse> _fixtureWorkerEntrypoint(
  PluginWorkerContext context,
  Object? payload,
) async {
  if (payload == 'http-call') {
    final result =
        await (context.hostCall('http.send', {
              'method': 'GET',
              'url': 'https://api.example.com/',
              'responseKind': 'bytes',
              'followRedirects': true,
              'query': <Object?>[],
              'defaults': <String, String>{},
              'headers': <String, String>{},
              'timeoutMicros': null,
              'body': null,
            })!
            as Future<Object?>);
    return PluginInvocationResponse.success({
      'sections': const <Object?>[],
      'sorts': const <Object?>[],
      'failure': (result! as Map<Object?, Object?>)['code'],
    });
  }
  if (payload == 'transport-echo') return PluginInvocationResponse.success(context.request.params);
  if (payload == 'profile-capture') {
    final info = context.hostCall('runtime.info', null)! as Map<String, Object?>;
    return PluginInvocationResponse.success({
      'version': context.request.pluginApiVersion,
      'operations': context.allowedOperations.map((operation) => operation.id).toList(),
      'capabilities': info['capabilities'],
    });
  }
  if (payload == 'native-sleep') {
    context.hostCall('logger.write', {
      'level': 'info',
      'message': 'native-sleep',
      'details': null,
    });
    sleep(const Duration(seconds: 2));
  }
  if (payload == 'parallel-host') {
    final first =
        context.hostCall('storage.get', {
              'key': '${context.request.invocationId}-first',
            })!
            as Future<Object?>;
    final second =
        context.hostCall('storage.get', {
              'key': '${context.request.invocationId}-second',
            })!
            as Future<Object?>;
    final results = await Future.wait([first, second]);
    if ((results[0]! as Map<Object?, Object?>)['value'] != 'first' ||
        (results[1]! as Map<Object?, Object?>)['value'] != 'second') {
      return PluginInvocationResponse.failure(
        PluginError(category: PluginErrorCategory.engineFailure, code: 'fixture.responses_mixed'),
      );
    }
  }
  if (payload == 'host-call-total-limit') {
    for (var index = 0; index < 257; index++) {
      final response =
          await (context.hostCall('storage.has', {'key': 'key-$index'})! as Future<Object?>);
      if ((response! as Map<Object?, Object?>)['value'] != false) {
        return PluginInvocationResponse.failure(
          PluginError(
            category: PluginErrorCategory.engineFailure,
            code: 'fixture.response_invalid',
          ),
        );
      }
    }
  }
  if (payload == 'late-host') {
    await (context.hostCall('storage.get', {'key': 'late'})! as Future<Object?>);
  }
  if (payload == 'unknown-host-call') {
    await (context.hostCall('unknown.capability', null)! as Future<Object?>);
  }
  if (payload == 'forged-settings') {
    await (context.hostCall('settings.get', {
          'id': 'token',
          'type': 'String',
          'installationId': 'other-installation',
        })!
        as Future<Object?>);
  }
  if (payload == 'bad-runtime-shape') {
    await (context.hostCall('runtime.info', {'installationId': 'other-installation'})!
        as Future<Object?>);
  }
  if (payload == 'bad-storage-batch') {
    await (context.hostCall('storage.batch', {
          'operations': [
            {'method': 'get', 'key': 'private'},
          ],
        })!
        as Future<Object?>);
  }
  if (payload == 'substituted-reply-port') {
    final foreign = ReceivePort();
    context.supervisorPort.send(
      PluginWorkerReady(context.request.invocationId, foreign.sendPort),
    );
    await Completer<void>().future;
  }
  if (payload == 'replay-pending') {
    await (context.hostCall('storage.get', {'key': 'replay'})! as Future<Object?>);
  }
  if (payload == 'forged-oversized-log') {
    context.hostCall('logger.write', {
      'level': 'info',
      'message': 'x' * 2049,
      'details': null,
    });
  }
  if (payload == 'forged-invalid-log-level') {
    context.hostCall('logger.write', {
      'level': 'fatal',
      'message': 'must not dispatch',
      'details': null,
    });
  }
  if (payload == 'oversized-host-call') {
    await (context.hostCall('storage.set', {
          'key': 'oversized',
          'value': 'x' * (256 * 1024),
        })!
        as Future<Object?>);
  }
  if (payload == 'never') await Completer<void>().future;
  if (payload == 'validate-params') {
    final expected = <String, Object?>{
      'values': <String, Object?>{
        'language': <String, Object?>{'kind': 'text', 'value': 'en'},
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
      'sections': <Object?>[],
      'sorts': <Object?>[],
    }),
  };
}

Future<PluginInvocationResponse> _substitutedWorkerEntrypoint(
  PluginWorkerContext context,
  Object? payload,
) async => PluginInvocationResponse.failure(
  PluginError(
    category: PluginErrorCategory.engineFailure,
    code: 'fixture.entrypoint_substituted',
  ),
);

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

Future<PluginInvocationResponse> _invoke(
  PluginRuntimeExecutor executor,
  PluginExecutableArtifact artifact, {
  String invocationId = 'invoke-1',
  String method = 'getSearchSchema',
  Object? params,
  PluginCancellationToken? cancellation,
  Duration hardDeadline = const Duration(seconds: 2),
}) {
  return executor.invoke(
    artifact: artifact,
    invocationId: invocationId,
    method: method,
    params: params,
    limits: PluginInvocationLimits(hardDeadline: hardDeadline),
    cancellationToken: cancellation,
  );
}

final class _DirectRequest implements PluginInvocationRequest {
  const _DirectRequest();
  @override
  String get invocationId => 'snapshot-test';
  @override
  String get pluginId => 'dev.shinga.snapshot-test';
  @override
  String get pluginVersion => '1.0.0';
  @override
  int get pluginApiVersion => 1;
  @override
  String get method => 'search';
  @override
  Object? get params => null;
}

Future<void> _requirePhysicalRelease(PluginInvocationScheduler scheduler) async {
  final cancellation = PluginCancellationController();
  final held = <PluginSchedulerLease>[];
  try {
    // Reserve all configured slots, so admission proves every old worker exited.
    for (var index = 0; index < scheduler.maxConcurrent; index++) {
      final decision = await scheduler
          .schedule('physical-release-probe', cancellationToken: cancellation.token)
          .timeout(const Duration(seconds: 3));
      expect(decision.lease, isNotNull);
      held.add(decision.lease!);
    }
    for (final lease in held) {
      lease.releaseConfirmed();
    }
    held.clear();
    expect(scheduler.active, 0);
    expect(scheduler.quarantined, 0);
  } finally {
    cancellation.cancel();
    for (final lease in held) {
      lease.releaseConfirmed();
    }
  }
}

final class _DeferredHost implements PluginHostCapabilities {
  final started = Completer<void>();
  final prepared = Completer<PluginHostSession?>();
  PluginCancellationToken? token;

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) {
    token = cancellationToken;
    started.complete();
    return prepared.future;
  }
}

final class _ControlledHost implements PluginHostCapabilities {
  const _ControlledHost(this.session);
  final _ControlledHostSession session;

  @override
  Future<PluginHostSession?> prepare(
    PluginExecutableArtifact artifact,
    PluginCancellationToken? cancellationToken,
  ) async => session;
}

final class _ControlledHostSession implements PluginHostSession {
  final Map<String, Completer<PluginStorageOutcome>> _waiting = {};
  final List<String> captured = [];
  int calls = 0;
  int logs = 0;
  final sleepStarted = Completer<void>();
  final httpStarted = Completer<void>();
  Completer<PluginHttpOutcome>? httpAnswer;
  PluginCancellationToken? callToken;
  int droppedLogs = 0;
  int _waitUntil = 0;
  Completer<void>? _reached;

  @override
  PluginHostSnapshot get snapshot => PluginHostSnapshot(
    settings: {},
    platform: 'windows',
    locale: LocaleTag.tryParse('en')!,
  );

  Future<void> untilCalls(int count) {
    if (calls >= count) return Future<void>.value();
    _waitUntil = count;
    return (_reached = Completer<void>()).future.timeout(const Duration(seconds: 3));
  }

  void answer(String key, String value) => _waiting[key]!.complete(PluginStorageSuccess(value));

  @override
  Future<PluginStorageOutcome> call(
    PluginStorageCommand command,
    PluginCancellationToken? cancellationToken,
  ) {
    callToken = cancellationToken;
    calls++;
    if (_reached case final reached? when calls >= _waitUntil) {
      _reached = null;
      reached.complete();
    }
    if (command.operation == PluginHostOperation.storageHas) {
      return Future<PluginStorageOutcome>.value(PluginStorageSuccess(false));
    }
    final key = (command as PluginStorageRead).key;
    return (_waiting[key] = Completer<PluginStorageOutcome>()).future;
  }

  @override
  Future<PluginHttpOutcome> http(
    PluginHttpCommand command,
    PluginCancellationToken? cancellationToken,
  ) {
    if (!httpStarted.isCompleted) httpStarted.complete();
    final answer = httpAnswer;
    return answer == null ? Future.error(StateError('No HTTP fixture reply')) : answer.future;
  }

  @override
  bool log(PluginHostLog payload, String invocationId, int callId) {
    logs++;
    if (payload.message == 'native-sleep' && !sleepStarted.isCompleted) sleepStarted.complete();
    return true;
  }

  @override
  void dropLogs(int count) => droppedLogs += count;

  @override
  void capture(String code, String invocationId, [int? callId]) => captured.add(code);
}

final class _SnapshotMap extends MapBase<String, PluginSettingSnapshot> {
  _SnapshotMap(this.backing, {int? cardinality, Iterable<String>? keys, this.changedLength})
    : cardinality = cardinality ?? backing.length,
      _keys = keys ?? backing.keys.toList();

  final Map<String, PluginSettingSnapshot> backing;
  final int cardinality;
  final Iterable<String> _keys;
  final int? changedLength;
  int _lengthReads = 0;
  int reads = 0;
  void Function()? onRead;

  @override
  int get length => _lengthReads++ == 0 ? cardinality : changedLength ?? cardinality;
  @override
  Iterable<String> get keys => _keys;
  @override
  PluginSettingSnapshot? operator [](Object? key) {
    reads++;
    final entry = backing[key];
    onRead?.call();
    return entry;
  }

  @override
  void operator []=(String key, PluginSettingSnapshot value) => throw UnsupportedError('readonly');
  @override
  void clear() => throw UnsupportedError('readonly');
  @override
  PluginSettingSnapshot? remove(Object? key) => throw UnsupportedError('readonly');
}

final class _SnapshotList extends ListBase<String> {
  _SnapshotList(this.items, this.cardinality, {this.changedLength});
  final List<String> items;
  final int cardinality;
  final int? changedLength;
  int _lengthReads = 0;

  @override
  int get length => _lengthReads++ == 0 ? cardinality : changedLength ?? cardinality;
  @override
  set length(int value) => throw UnsupportedError('readonly');
  @override
  Iterator<String> get iterator => items.iterator;
  @override
  String operator [](int index) => items[index];
  @override
  void operator []=(int index, String value) => throw UnsupportedError('readonly');
}

final class _SnapshotSet extends SetBase<String> {
  _SnapshotSet(this.items, this.cardinality, {this.changedLength});
  final List<String> items;
  final int cardinality;
  final int? changedLength;
  int _lengthReads = 0;

  @override
  int get length => _lengthReads++ == 0 ? cardinality : changedLength ?? cardinality;
  @override
  Iterator<String> get iterator => items.iterator;
  @override
  bool contains(Object? element) => items.contains(element);
  @override
  String? lookup(Object? element) => contains(element) ? element! as String : null;
  @override
  bool add(String value) => throw UnsupportedError('readonly');
  @override
  bool remove(Object? value) => throw UnsupportedError('readonly');
  @override
  Set<String> toSet() => items.toSet();
}

final class _SettingReadPayload extends MapBase<String, Object?> {
  int idReads = 0;
  int typeReads = 0;

  @override
  Iterable<String> get keys => const ['id', 'type'];
  @override
  Object? operator [](Object? key) => switch (key) {
    'id' => ++idReads == 1 ? 'tags' : 'unknown',
    'type' => ++typeReads == 1 ? 'List<String>' : 'String',
    _ => null,
  };
  @override
  void operator []=(String key, Object? value) => throw UnsupportedError('readonly');
  @override
  void clear() => throw UnsupportedError('readonly');
  @override
  Object? remove(Object? key) => throw UnsupportedError('readonly');
}
