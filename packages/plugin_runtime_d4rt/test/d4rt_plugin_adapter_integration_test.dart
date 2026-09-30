import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:test/test.dart';

void main() {
  test('executes untouched author source through separate dispatcher and SDK modules', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
// import 'package:not_a_real_dependency/comment.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: [
    SourceTitlePreview(
      id: SourceTitleId('title-1'),
      title: LocalizedText({LocaleTag.tryParse('en')!: 'Title'}),
      cover: null,
      status: TitleStatus.ongoing,
    ),
  ]);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  String _importLookingText() => "import 'dart:io';";
}
''';
    final response = await _invoke(
      source,
      method: 'getSearchSchema',
    );

    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {
      'types': <Object?>[],
      'statuses': <Object?>[],
      'genres': <Object?>[],
      'categories': <Object?>[],
      'sorts': <Object?>[],
      'customFilters': <Object?>[],
    });
    final search = await _invoke(
      source,
      method: 'search',
      params: {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
      },
    );
    expect(search.isSuccess, isTrue, reason: search.error?.code);
    expect(search.result, {
      'items': [
        {
          'id': 'title-1',
          'title': {'en': 'Title'},
          'cover': null,
          'status': 'ongoing',
        },
      ],
    });
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'without an installation, profile support remains visible while storage is denied',
    () async {
      const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    var denied = '';
    try {
      await context.storage.has('not-installed');
    } on SourceStorageException catch (error) {
      denied = error.code;
    }
    var setting = '';
    try {
      await context.settings.get<String>('not-declared');
    } on SourceSettingsException catch (error) {
      setting = error.code;
    }
    return SourceSearchResult(items: const [], nextContinuation: {
      'supported': context.runtimeInfo.capabilities.contains('storage'),
      'platform': context.runtimeInfo.platform,
      'locale': context.runtimeInfo.locale.value,
      'setting': setting,
      'storage': denied,
    });
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
      final response = await _invoke(
        source,
        method: 'search',
        params: {
          'filters': {
            'types': <Object?>[],
            'statuses': <Object?>[],
            'genres': <Object?>[],
            'categories': <Object?>[],
          },
        },
      );

      expect(response.isSuccess, isTrue, reason: response.error?.code);
      expect(response.result, {
        'items': <Object?>[],
        'nextContinuation': {
          'supported': true,
          'platform': isA<String>(),
          'locale': 'en',
          'setting': 'settings.unknown_id',
          'storage': 'capability.denied',
        },
      });
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('maps all five typed provider exceptions to exact safe outcomes', () async {
    const cases = <String, ({String method, String code})>{
      'SourceUnsupportedException': (method: 'getTitle', code: 'source.unsupported'),
      'SourceNotFoundException': (method: 'getTitle', code: 'source.not_found'),
      'SourceInvalidRequestException': (method: 'getTitle', code: 'source.invalid_request'),
      'SourceTemporarilyUnavailableException': (
        method: 'getTitle',
        code: 'source.temporarily_unavailable',
      ),
      'SourceRateLimitedException': (method: 'getTitle', code: 'source.rate_limited'),
    };
    for (final entry in cases.entries) {
      final response = await _invoke(
        _throwingSource(entry.key),
        method: entry.value.method,
        params: 'title-id',
      );
      expect(response.error?.category, PluginErrorCategory.pluginException);
      expect(response.error?.code, entry.value.code);
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('optional default and generic author exception remain safe plugin outcomes', () async {
    final unsupported = await _invoke(_baseSource, method: 'getHome');
    final generic = await _invoke(
      _throwingSource('StateError'),
      method: 'getTitle',
      params: 'title-id',
    );

    expect(unsupported.error?.code, 'source.unsupported');
    expect(unsupported.error?.category, PluginErrorCategory.pluginException);
    expect(generic.error?.code, 'plugin.exception');
    expect(generic.error?.category, PluginErrorCategory.pluginException);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('fresh workers isolate provider instance state across invocations', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  int _calls = 0;
  Future<SourceSearchSchema> getSearchSchema() async {
    _calls += 1;
    if (_calls != 1) throw StateError('state leaked');
    return SourceSearchSchema();
  }
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';

    final first = await _invoke(source, method: 'getSearchSchema');
    final second = await _invoke(source, method: 'getSearchSchema');

    expect(first.isSuccess, isTrue, reason: first.error?.code);
    expect(second.isSuccess, isTrue, reason: second.error?.code);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('rejects oversized continuation before full traversal or worker spawn', () async {
    final continuation = _OversizedContinuation();
    var spawned = false;

    final response = await _invoke(
      _baseSource,
      method: 'search',
      params: {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
        'continuation': continuation,
      },
      workerSpawner: (spawn) {
        spawned = true;
        return spawn();
      },
    );

    expect(response.error?.category, PluginErrorCategory.protocolViolation);
    expect(response.error?.code, 'api.params_invalid');
    expect(continuation.reads, lessThan(continuation.length));
    expect(spawned, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('queued invocation retains the canonical nested params snapshot', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    return SourceSearchResult(
      items: const [],
      nextContinuation: request.customFilters['mode'],
    );
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    final scheduler = PluginInvocationScheduler(maxConcurrent: 1);
    final lease = (await scheduler.schedule('blocker')).lease!;
    final params = <String, Object?>{
      'filters': {
        'types': <Object?>[],
        'statuses': <Object?>[],
        'genres': <Object?>[],
        'categories': <Object?>[],
      },
      'customFilters': {
        'mode': 'before',
        'nested': {'value': 'before'},
      },
    };
    final pending = _invoke(source, method: 'search', params: params, scheduler: scheduler);
    while (scheduler.queued == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    final custom = params['customFilters']! as Map<String, Object?>;
    custom['mode'] = 'after';
    (custom['nested']! as Map<String, Object?>)['value'] = 'after';
    lease.releaseConfirmed();

    final response = await pending;
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {'items': <Object?>[], 'nextContinuation': 'before'});
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('interpreted search observes nested immutable host views', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final options = request.customFilters['options'] as Map<String, Object?>;
    final pages = request.continuation as Map<String, Object?>;
    return SourceSearchResult(
      items: const [],
      nextContinuation: {
        'type': request.filters.types.single.id,
        'category': request.filters.categories.single.id,
        'mode': (options['choices'] as List<Object?>).single,
        'page': (pages['pages'] as List<Object?>).single,
        'sort': request.sort!.sort.name,
      },
    );
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
    final params = UnmodifiableMapView<String, Object?>({
      'filters': UnmodifiableMapView<String, Object?>({
        'types': List<Object?>.unmodifiable(['manga']),
        'statuses': const <Object?>[],
        'genres': const <Object?>[],
        'categories': UnmodifiableListView<Object?>(['full_color']),
      }),
      'customFilters': UnmodifiableMapView<String, Object?>({
        'options': UnmodifiableMapView<String, Object?>({
          'choices': UnmodifiableListView<Object?>(['view']),
        }),
      }),
      'sort': UnmodifiableMapView<String, Object?>({
        'sort': 'relevance',
        'direction': 'ascending',
      }),
      'continuation': UnmodifiableMapView<String, Object?>({
        'pages': List<Object?>.unmodifiable(['next']),
      }),
    });

    final response = await _invoke(source, method: 'search', params: params);
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {
      'items': <Object?>[],
      'nextContinuation': {
        'type': 'manga',
        'category': 'full_color',
        'mode': 'view',
        'page': 'next',
        'sort': 'relevance',
      },
    });
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('provider invokes a private unnamed redirecting factory', () async {
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
abstract class _Selection {
  _Selection._();
  factory _Selection() = _Selected;
  String get value;
}
final class _Selected extends _Selection {
  _Selected() : super._();
  String get value => 'from-factory';
}
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async =>
      SourceSearchResult(items: const [], nextContinuation: _Selection().value);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';

    final response = await _invoke(
      source,
      method: 'search',
      params: {
        'filters': {
          'types': <Object?>[],
          'statuses': <Object?>[],
          'genres': <Object?>[],
          'categories': <Object?>[],
        },
      },
    );
    expect(response.isSuccess, isTrue, reason: response.error?.code);
    expect(response.result, {'items': <Object?>[], 'nextContinuation': 'from-factory'});
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<PluginInvocationResponse> _invoke(
  String source, {
  required String method,
  Object? params,
  PluginInvocationScheduler? scheduler,
  Future<Isolate> Function(Future<Isolate> Function() spawn)? workerSpawner,
}) async {
  final wire = PluginWireProtocolRegistry.builtIn();
  final api = PluginApiRegistry(
    adapters: const [D4rtPluginApiV1Profile()],
    wireProtocols: wire,
  );
  final adapters = PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]);
  final inspector = PluginPackageInspector(
    manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
    apiRegistry: api,
    adapterRegistry: adapters,
  );
  final package = MemoryPluginPackageReader(
    files: {
      pluginManifestPath: utf8.encode(
        jsonEncode({
          'manifestVersion': 1,
          'id': 'dev.shinga.d4rt-fixture',
          'name': 'D4rt Fixture',
          'version': '1.0.0',
          'pluginApiVersion': 1,
          'entry': 'index.dart',
        }),
      ),
      'index.dart': utf8.encode(source),
    },
  );
  final inspected = await inspector.inspect(package);
  expect(
    inspected,
    isA<ValidPluginPackage>(),
    reason: inspected.diagnostics
        .map((diagnostic) => '${diagnostic.code}: ${diagnostic.message}')
        .join('\n'),
  );
  final artifact = (inspected as ValidPluginPackage).artifact;
  final executor = PluginRuntimeExecutor(
    apiRegistry: api,
    adapters: adapters,
    scheduler: scheduler ?? PluginInvocationScheduler(),
    currentLocale: () => LocaleTag.tryParse('en')!,
  );
  Future<PluginInvocationResponse> invoke() => executor.invoke(
    artifact: artifact,
    invocationId: 'invoke-1',
    method: method,
    params: params,
    limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 5)),
  );
  return await (workerSpawner == null
      ? invoke()
      : runZoned(
          invoke,
          zoneValues: {#pluginRuntimeWorkerSpawner: workerSpawner},
        ));
}

final class _OversizedContinuation extends ListBase<Object?> {
  int reads = 0;

  @override
  int get length => 1000;

  @override
  set length(int value) => throw UnsupportedError('immutable fixture');

  @override
  Object? operator [](int index) {
    reads += 1;
    return 'a' * 20;
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('immutable fixture');
  }
}

String _throwingSource(String exception) {
  final expression = exception == 'StateError'
      ? "throw StateError('unsafe raw detail')"
      : 'throw const $exception()';
  return _baseSource.replaceFirst(
    'throw const SourceNotFoundException()',
    expression,
  );
}

const _baseSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async { return SourceSearchSchema(); }
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
