import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_plugin_conformance.dart';
import 'package:plugin_runtime_d4rt/src/generated/sdk_source.dart';
import 'package:test/test.dart';

void main() {
  test('exact D4rt profile accepts introspection for a valid provider', () async {
    final result = await _inspect(_validSource);

    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('registered compatible non-concrete adapter admits a valid D4rt provider', () async {
    final result = await _inspect(_validSource, apiAdapter: const _CompatibleApiAdapter());

    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('registered adapter with the wrong D4rt bridge cannot admit a provider', () async {
    final result = await _inspect(
      _validSource,
      apiAdapter: const _CompatibleApiAdapter(runtimeProfileId: 'other-d4rt-profile'),
    );

    expect(result, isA<InvalidPluginPackage>());
    expect(result.diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.bridge_unavailable',
    ]);
  });

  test('registered adapter with a substituted SDK URI cannot admit a provider', () async {
    final result = await _inspect(
      _validSource,
      apiAdapter: const _CompatibleApiAdapter(
        trustedSdkUri: 'package:untrusted_sdk/untrusted_sdk.dart',
      ),
    );

    expect(result, isA<InvalidPluginPackage>());
    expect(result.diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.bridge_unavailable',
    ]);
  });

  test('direct D4rt inspection accepts a compatible non-concrete adapter', () {
    const adapter = _CompatibleApiAdapter();
    final diagnostics = const D4rtPluginConformanceInspector().inspect(
      _validSource,
      relativePath: 'index.dart',
      apiAdapter: adapter,
      runtimeBridgeIdentity: adapter.bridgeForRuntime('d4rt')!,
      sdkSources: apiV1SdkSources,
    );

    expect(diagnostics, isEmpty);
  });

  test('direct D4rt inspection rejects an identity not selected by its adapter', () {
    const adapter = _CompatibleApiAdapter(runtimeProfileId: 'other-d4rt-profile');
    final diagnostics = const D4rtPluginConformanceInspector().inspect(
      _validSource,
      relativePath: 'index.dart',
      apiAdapter: adapter,
      runtimeBridgeIdentity: const D4rtPluginApiV1Profile().bridgeForRuntime('d4rt')!,
      sdkSources: apiV1SdkSources,
    );

    expect(diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.bridge_unavailable',
    ]);
  });

  test('registered adapter selecting another wire version cannot admit a provider', () async {
    final result = await _inspect(
      _validSource,
      apiAdapter: const _CompatibleApiAdapter(selectedWireVersion: 2),
      wireProtocols: PluginWireProtocolRegistry(const [
        PluginWireProtocolV1(),
        _OtherWireProtocol(),
      ]),
    );

    expect(result, isA<InvalidPluginPackage>());
    expect(result.diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.bridge_unavailable',
    ]);
  });

  test('D4rt profile rejects a different host operation catalogue', () async {
    final result = await _inspect(
      _validSource,
      apiAdapter: const _CompatibleApiAdapter(
        advertisedHostOperations: {PluginHostOperation.runtimeInfo},
      ),
    );
    expect(result, isA<InvalidPluginPackage>());
    expect(result.diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.bridge_unavailable',
    ]);
  });

  test('registered adapter with a different method contract cannot admit a provider', () async {
    final result = await _inspect(
      _validSource,
      apiAdapter: const _CompatibleApiAdapter(
        advertisedMethodNames: ['getSearchSchema', 'search', 'getTitle', 'getInitialReadUrl'],
        advertisedOptionalMethods: {'getInitialReadUrl'},
      ),
    );

    expect(result, isA<InvalidPluginPackage>());
    expect(result.diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.bridge_unavailable',
    ]);
  });

  test('generic safety rejects top-level initializers before D4rt analysis', () async {
    final result = await _inspect(
      _validSource.replaceFirst(
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';\n"
            "final trap = (() { throw StateError('must not run'); })();",
      ),
    );

    expect(result, isA<InvalidPluginPackage>());
    expect(
      result.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.source.top_level_state_forbidden'),
    );
  });

  test('substituted SDK declarations are rejected before interpreter loading', () {
    const profile = D4rtPluginApiV1Profile();
    final substituted = Map<String, String>.of(apiV1SdkSources);
    substituted['package:shinga_plugin_sdk/src/source_provider.dart'] =
        "final trap = throw StateError('untrusted SDK must not load');";
    final diagnostics = const D4rtPluginConformanceInspector().inspect(
      _validSource,
      relativePath: 'index.dart',
      apiAdapter: profile,
      runtimeBridgeIdentity: profile.bridgeForRuntime('d4rt')!,
      sdkSources: substituted,
    );

    expect(diagnostics.map((diagnostic) => diagnostic.code), [
      'plugin.api.contract_unavailable',
    ]);
  });

  test('exact profile rejects a provider bound to the wrong base class', () async {
    final result = await _inspect(_validSource.replaceFirst('SourceProviderBase', 'Object'));

    expect(result, isA<InvalidPluginPackage>());
    expect(
      result.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.api.provider_declaration_invalid'),
    );
  });

  test('generic safety permits only the selected profile import surface', () async {
    final forbiddenImport = await _inspect("import 'dart:io';\n$_validSource");
    final filteredSdkImport = await _inspect(
      _validSource.replaceFirst(
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart' show SourceProviderBase;",
      ),
    );

    expect(
      forbiddenImport.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.source.import_forbidden'),
    );
    expect(
      filteredSdkImport.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.source.required_import_invalid'),
    );
  });

  test('exact profile rejects public declarations outside its contract', () async {
    final extraClass = await _inspect(
      _validSource.replaceFirst(
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';\nfinal class Extra {}",
      ),
    );
    final extraMember = await _inspect(
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'void extra() {}\n  Future<SourceSearchSchema> getSearchSchema()',
      ),
    );
    final reservedMember = await _inspect(
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'SourceContext get context => super.context;\n  Future<SourceSearchSchema> getSearchSchema()',
      ),
    );

    expect(
      extraClass.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.api.provider_count_invalid'),
    );
    expect(
      extraMember.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.api.provider_member_forbidden'),
    );
    expect(
      reservedMember.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.api.reserved_member_override'),
    );
  });

  test('exact profile rejects missing methods and non-zero construction', () async {
    final missingMethod = await _inspect(
      _validSource
          .replaceFirst('final class SourceProvider', 'abstract class SourceProvider')
          .replaceFirst(
            'Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);',
            '',
          ),
    );
    final namedConstructor = await _inspect(
      _validSource.replaceFirst(
        'final class SourceProvider extends SourceProviderBase {',
        'final class SourceProvider extends SourceProviderBase {\n  SourceProvider.named();',
      ),
    );

    expect(
      missingMethod.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.api.method_missing'),
    );
    expect(
      namedConstructor.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.api.constructor_invalid'),
    );
  });

  test('exact profile accepts the frozen import allowlist and private author factory', () async {
    final source = _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'dart:async';\n"
          "import 'dart:collection';\n"
          "import 'dart:convert';\n"
          "import 'dart:math';\n"
          "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';\n"
          'abstract class _Selection {\n'
          '  _Selection._();\n'
          '  factory _Selection() = _Selected;\n'
          '}\n'
          'final class _Selected extends _Selection {\n'
          '  _Selected() : super._();\n'
          '}',
    );

    final result = await _inspect(source);
    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('exact profile accepts a Future-returning implementation without async syntax', () async {
    final source = _validSource.replaceFirst(
      'getSearchSchema() async => SourceSearchSchema()',
      'getSearchSchema() => Future.value(SourceSearchSchema())',
    );
    final result = await _inspect(source);
    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('inspection does not invoke provider methods while checking signatures', () async {
    final source = _validSource.replaceFirst(
      'getSearchSchema() async => SourceSearchSchema()',
      "getSearchSchema() async => throw StateError('provider method must not run')",
    );
    final result = await _inspect(source);
    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  final rejectedShapes = <String, (String, String)>{
    'public top-level function': (
      '$_validSource\nvoid visible() {}',
      'plugin.api.provider_count_invalid',
    ),
    'public top-level enum': (
      '$_validSource\nenum Visible { item }',
      'plugin.api.provider_count_invalid',
    ),
    'public top-level typedef': (
      '$_validSource\ntypedef Visible = String;',
      'plugin.api.provider_count_invalid',
    ),
    'non-final provider': (
      _validSource.replaceFirst('final class SourceProvider', 'class SourceProvider'),
      'plugin.api.provider_declaration_invalid',
    ),
    'nonzero unnamed constructor': (
      _validSource.replaceFirst(
        'final class SourceProvider extends SourceProviderBase {',
        'final class SourceProvider extends SourceProviderBase {\n'
            '  SourceProvider(int argument);',
      ),
      'plugin.api.constructor_invalid',
    ),
    'optional positional argument': (
      _validSource.replaceFirst(
        'search(SourceSearchRequest request)',
        'search([SourceSearchRequest? request])',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'named argument': (
      _validSource.replaceFirst(
        'getTitle(SourceTitleId id)',
        'getTitle({required SourceTitleId id})',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'non-Future result': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema() async =>',
        'SourceSearchSchema getSearchSchema() =>',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'wrong return type': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'Future<Object> getSearchSchema()',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'wrong required argument': (
      _validSource.replaceFirst(
        'search(SourceSearchRequest request)',
        'search(Object request)',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'optional method signature': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'Future<Object> getHome() => Future.value(SourceHome(const []));\n'
            '  Future<SourceSearchSchema> getSearchSchema()',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'optional reader parameter': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        "Future<Uri> getInitialReadUrl(String id) async => Uri.parse('https://example.com');\n"
            '  Future<SourceSearchSchema> getSearchSchema()',
      ),
      'plugin.api.method_signature_invalid',
    ),
  };
  for (final entry in rejectedShapes.entries) {
    test('exact profile rejects ${entry.key} before provider execution', () async {
      final result = await _inspect(entry.value.$1);
      expect(result, isA<InvalidPluginPackage>());
      expect(
        result.diagnostics.map((diagnostic) => diagnostic.code),
        contains(entry.value.$2),
        reason: _diagnostics(result),
      );
    });
  }

  test('preflight rejection does not expose author source in diagnostics', () async {
    const secret = 'PRIVATE_AUTHOR_SOURCE_TOKEN';
    final result = await _inspect(
      _validSource.replaceFirst(
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';\n"
            "final trap = '$secret';",
      ),
    );

    expect(
      result.diagnostics.map((diagnostic) => diagnostic.code),
      contains('plugin.source.top_level_state_forbidden'),
    );
    expect(_diagnostics(result), isNot(contains(secret)));
  });
}

Future<PluginPackageInspection> _inspect(
  String source, {
  PluginApiAdapter apiAdapter = const D4rtPluginApiV1Profile(),
  PluginWireProtocolRegistry? wireProtocols,
}) {
  final wire = wireProtocols ?? PluginWireProtocolRegistry.builtIn();
  final api = PluginApiRegistry(adapters: [apiAdapter], wireProtocols: wire);
  return PluginPackageInspector(
    manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
    apiRegistry: api,
    adapterRegistry: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
  ).inspect(
    MemoryPluginPackageReader(
      files: {
        pluginManifestPath: utf8.encode(
          jsonEncode({
            'manifestVersion': 1,
            'id': 'dev.shinga.conformance-fixture',
            'name': 'Conformance Fixture',
            'version': '1.0.0',
            'pluginApiVersion': 1,
            'entry': 'index.dart',
          }),
        ),
        'index.dart': utf8.encode(source),
      },
    ),
  );
}

String _diagnostics(PluginPackageInspection result) {
  return result.diagnostics
      .map((diagnostic) => '${diagnostic.code}: ${diagnostic.message}')
      .join('\n');
}

final class _CompatibleApiAdapter implements PluginApiAdapter {
  const _CompatibleApiAdapter({
    this.runtimeProfileId = D4rtPluginApiV1Profile.bridgeProfileId,
    this.trustedSdkUri = 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart',
    this.selectedWireVersion,
    this.advertisedMethodNames,
    this.advertisedOptionalMethods,
    this.advertisedHostOperations,
  });

  final String runtimeProfileId;
  final int? selectedWireVersion;
  final List<String>? advertisedMethodNames;
  final Set<String>? advertisedOptionalMethods;
  final Set<PluginHostOperation>? advertisedHostOperations;

  @override
  final String trustedSdkUri;

  static const _profile = D4rtPluginApiV1Profile();

  @override
  int get pluginApiVersion => _profile.pluginApiVersion;

  @override
  int get wireProtocolVersion => selectedWireVersion ?? _profile.wireProtocolVersion;

  @override
  List<String> get methodNames => advertisedMethodNames ?? _profile.methodNames;
  @override
  Set<String> get requiredMethodNames => _profile.requiredMethodNames;

  @override
  Set<String> get optionalMethodNames => advertisedOptionalMethods ?? _profile.optionalMethodNames;

  @override
  Set<String> get capabilities => _profile.capabilities;

  @override
  Set<PluginHostOperation> get hostOperations =>
      advertisedHostOperations ?? _profile.hostOperations;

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
  Object? validateMethodParams(String method, Object? params) =>
      _profile.validateMethodParams(method, params);

  @override
  Object? validateMethodResult(String method, Object? result) =>
      _profile.validateMethodResult(method, result);
}

final class _OtherWireProtocol implements PluginWireProtocol {
  const _OtherWireProtocol();

  static const _delegate = PluginWireProtocolV1();

  @override
  int get version => 2;

  @override
  PluginInvocationRequest decodeInvocationRequest(Object? value) =>
      _delegate.decodeInvocationRequest(value);

  @override
  Map<String, Object?> encodeInvocationRequest(PluginInvocationRequest request) =>
      _delegate.encodeInvocationRequest(request);

  @override
  PluginInvocationResponse decodeInvocationResponse(Object? value) =>
      _delegate.decodeInvocationResponse(value);

  @override
  Map<String, Object?> encodeInvocationResponse(PluginInvocationResponse response) =>
      _delegate.encodeInvocationResponse(response);

  @override
  PluginInvocationResponse createInvocationFailure(PluginError error) =>
      _delegate.createInvocationFailure(error);
}

const _validSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
