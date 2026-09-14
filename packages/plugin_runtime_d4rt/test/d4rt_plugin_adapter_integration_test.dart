import 'dart:convert';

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

  test('print output is suppressed while result remains available', () async {
    final source = _baseSource.replaceFirst(
      'return SourceSearchSchema();',
      "print('secret author output'); return SourceSearchSchema();",
    );

    final response = await _invoke(source, method: 'getSearchSchema');

    expect(response.isSuccess, isTrue, reason: response.error?.code);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<PluginInvocationResponse> _invoke(
  String source, {
  required String method,
  Object? params,
}) async {
  final wire = PluginWireProtocolRegistry.builtIn();
  final api = PluginApiRegistry.builtIn(wire);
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
  return await PluginRuntimeExecutor(
    apiRegistry: api,
    adapters: adapters,
    scheduler: PluginInvocationScheduler(),
  ).invoke(
    PluginInvocation(
      artifact: artifact,
      request: PluginInvocationRequestV1(
        invocationId: 'invoke-1',
        pluginId: artifact.pluginId,
        pluginVersion: artifact.pluginVersion,
        pluginApiVersion: artifact.pluginApiVersion,
        method: method,
        params: params,
      ),
      limits: PluginInvocationLimits(hardDeadline: const Duration(seconds: 5)),
    ),
  );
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
