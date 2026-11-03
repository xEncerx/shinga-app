import 'dart:async';
import 'dart:convert';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_plugin_conformance.dart';
import 'package:plugin_runtime_d4rt/src/generated/sdk_source.dart';
import 'package:test/test.dart';

void main() {
  test('source directives preserve rejection order and exact UTF-16 ranges', () {
    const prefix = '// 😀 é\n';
    const export = "export 'package:unavailable/private.dart';";
    const forbidden = "import 'dart:io';";
    const source = '$prefix$export\n$forbidden\n$_validSource';
    final diagnostics = _sourceDiagnostics(source);
    expect(diagnostics.map((item) => item.code), [
      'plugin.source.directive_forbidden',
      'plugin.source.import_forbidden',
    ]);
    expect(diagnostics[0].sourceSpan!.offset, prefix.length);
    expect(diagnostics[0].sourceSpan!.length, export.length);
    expect(diagnostics[1].sourceSpan!.offset, source.indexOf(forbidden));
    expect(diagnostics[1].relativePath, 'entry.dart');
  });

  test('source inspection retains each direct import admission distinction', () {
    const sdk = "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';";
    final cases = <String, List<String>>{
      'library author;\n$_validSource': ['plugin.source.directive_forbidden'],
      _validSource.replaceFirst(sdk, "$sdk\npart 'other.dart';"): [
        'plugin.source.directive_forbidden',
      ],
      "import 'dart:math' deferred as math;\n$_validSource": ['plugin.source.directive_forbidden'],
      "import 'dart:math' if (dart.library.io) 'dart:io';\n$_validSource": [
        'plugin.source.directive_forbidden',
      ],
      _validSource.replaceFirst(sdk, ''): ['plugin.source.required_import_invalid'],
      '$sdk\n$_validSource': ['plugin.source.required_import_invalid'],
      _validSource.replaceFirst(
        sdk,
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart' as sdk;",
      ): [
        'plugin.source.required_import_invalid',
        'plugin.source.required_import_invalid',
      ],
      _validSource.replaceFirst(
        sdk,
        "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart' hide SourceProviderBase;",
      ): [
        'plugin.source.required_import_invalid',
        'plugin.source.required_import_invalid',
      ],
    };
    for (final entry in cases.entries) {
      expect(
        _sourceDiagnostics(entry.key).map((item) => item.code),
        entry.value,
        reason: entry.key,
      );
    }
    expect(_sourceDiagnostics("import 'dart:math' as math show max;\n$_validSource"), isEmpty);
  });

  test('malformed source retains safe messages and recovery spans', () {
    const source = '// 😀 private-token\nint broken = ;';
    final diagnostics = _sourceDiagnostics(source);
    expect(diagnostics, isNotEmpty);
    expect(diagnostics.every((item) => item.code == 'plugin.source.invalid_dart'), isTrue);
    expect(diagnostics.first.sourceSpan!.offset, source.indexOf(';'));
    expect(diagnostics.first.sourceSpan!.length, 1);
    expect(diagnostics.first.message, 'Entry must be valid Dart source.');
    expect(diagnostics.first.relativePath, 'entry.dart');
  });

  test('private aliases and unnamed extensions retain declaration-kind policy', () {
    for (final declaration in [
      'typedef _Hidden = int;',
      'typedef int _Hidden();',
      'class _Hidden = Object with _Marker; mixin _Marker {}',
      'extension on String {}',
      'extension type _Hidden(int value) {}',
    ]) {
      expect(
        _sourceDiagnostics('$_validSource\n$declaration').map((item) => item.code),
        contains('plugin.api.provider_count_invalid'),
      );
    }
    expect(_sourceDiagnostics('$_validSource\nextension _Hidden on String {}'), isEmpty);
  });

  test('recursive initializer policy rejects executable collection elements', () {
    for (final initializer in [
      '[if (true) 1]',
      '[for (final value in [1]) value]',
      '[...[1]]',
      "{'key': (() => 1)()}",
      r"'value: ${(() => 1)()}'",
      '-(1)',
    ]) {
      final diagnostics = _sourceDiagnostics(
        '$_validSource\nclass _Helper { static final value = $initializer; }',
      );
      expect(
        diagnostics.map((item) => item.code),
        contains('plugin.source.declaration_initialization_forbidden'),
      );
    }
    expect(
      _sourceDiagnostics(
        "$_validSource\nclass _Helper { static final value = [(-1), {'key': <int>{1, 2}}]; }",
      ),
      isEmpty,
    );
  });

  test(
    'author implementations cannot bypass closed search declaration or selection validation',
    () async {
      for (final attack in [
        '''
final class _UntrustedField implements SearchField {
  String get id => 'untrusted';
  LocalizedText get label => _label();
  SearchValue? get defaultValue => NumberValue(-1);
}
''',
        '''
final class _UntrustedField extends SearchField {
  _UntrustedField() : super(id: 'untrusted', label: _label());
  SearchValue? get defaultValue => NumberValue(-1);
}
''',
      ]) {
        final source =
            '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema(sections: [
    SearchSection(id: 's', label: _label(), kind: SearchSectionKind.basic,
      fields: [_UntrustedField()]),
  ]);
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    SearchSchemaValidator.validateValue(_UntrustedField(), const TextValue('wrong type'));
    return SourceSearchResult(items: [], nextContinuation: 'validation-bypassed');
  }
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
LocalizedText _label() => LocalizedText({LocaleTag.tryParse('en')!: 'Untrusted'});
$attack
''';
        final result = await _inspect(source);
        expect(result, isA<InvalidPluginPackage>());
        expect(
          result.diagnostics.map((diagnostic) => diagnostic.code),
          contains('plugin.api.closed_sdk_type_inheritance'),
        );
      }
    },
  );

  test(
    'private enum and mixin implementations cannot reopen the adapted sealed search model',
    () async {
      for (final declaration in [
        '''
enum _UntrustedField implements SearchField {
  value;
  String get id => 'untrusted';
  LocalizedText get label => LocalizedText({LocaleTag.tryParse('en')!: 'Untrusted'});
  SearchValue? get defaultValue => NumberValue(-1);
}
''',
        'mixin _UntrustedField implements SearchField {}',
        'class _UntrustedField with SearchField {}',
      ]) {
        final result = await _inspect('$_validSource\n$declaration');
        expect(result, isA<InvalidPluginPackage>());
        expect(
          result.diagnostics.map((diagnostic) => diagnostic.code),
          contains('plugin.api.closed_sdk_type_inheritance'),
        );
      }
    },
  );
  test('entry reader failures use the requested safe path, never exception data', () async {
    final result = await _inspect(_validSource, package: _UnreadableEntryReader());
    expect(result, isA<InvalidPluginPackage>());
    final diagnostic = result.diagnostics.single as PackageDiagnostic;
    expect(diagnostic.code, 'plugin.source.entry_unreadable');
    expect(diagnostic.relativePath, 'index.dart');
    expect(diagnostic.message, 'The declared Dart entry could not be read.');
    expect(_diagnostics(result), isNot(contains('private')));
  });

  test('profile classifies exactly the independently specified five source methods', () {
    const profile = D4rtPluginApiV1Profile();
    expect(profile.methodNames, [
      'getSearchSchema',
      'search',
      'getTitle',
      'getHome',
      'getInitialReadUrl',
    ]);
    expect(profile.requiredMethodNames, {'getSearchSchema', 'search', 'getTitle'});
    expect(profile.optionalMethodNames, {'getHome', 'getInitialReadUrl'});
  });

  test('exact D4rt profile accepts introspection for a valid provider', () async {
    final result = await _inspect(_validSource);

    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('registered compatible non-concrete adapter admits a valid D4rt provider', () async {
    final result = await _inspect(_validSource, apiAdapter: const _CompatibleApiAdapter());

    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('incoherent compiled bridge is rejected while linking the composition', () async {
    expect(
      () => _inspect(
        _validSource,
        apiAdapter: const _CompatibleApiAdapter(runtimeProfileId: 'other-d4rt-profile'),
      ),
      throwsArgumentError,
    );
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

  test(
    'inspection rejects executable initialization across declaration forms without host effects',
    () async {
      const trap = "(() { print('AUTHOR_INITIALIZER'); return 1; })()";
      final sources = [
        _validSource.replaceFirst(
          'extends SourceProviderBase {',
          'extends SourceProviderBase { static final _first = 0, _second = $trap;',
        ),
        for (final modifier in ['static final', 'static late final', 'static const'])
          for (final declaration in [
            'class _Helper',
            'mixin _Helper',
            'extension _Helper on String',
            'extension on String',
            'extension type _Helper(int value)',
          ])
            '$_validSource\n$declaration { $modifier first = 0, second = $trap; }',
        '$_validSource\nclass _Helper { static final value = $trap; }',
        '$_validSource\nmixin _Helper { static late final value = $trap; }',
        '$_validSource\nenum _Helper { value; static final extra = $trap; }',
        '$_validSource\nextension _Helper on String { static late final value = $trap; }',
        '$_validSource\nextension on String { static final value = $trap; }',
        '$_validSource\nenum _Helper { value($trap); const _Helper(this.number); final int number; }',
        '$_validSource\nenum _Helper { value; final number = $trap; }',
        '$_validSource\nenum _Helper { value; const _Helper() : number = $trap; final int number; }',
        '$_validSource\nenum _Helper { value; const _Helper([this.number = $trap]); final int number; }',
        '$_validSource\nclass _Helper { static final _value = "\${$trap}"; }',
        '$_validSource\nclass _Helper { static const _value = _Other(); } class _Other { const _Other(); }',
      ];
      final printed = <String>[];
      await runZoned(
        () async {
          for (final source in sources) {
            final result = await _inspect(source);
            expect(result, isA<InvalidPluginPackage>());
            expect(
              result.diagnostics.map((item) => item.code),
              contains('plugin.source.declaration_initialization_forbidden'),
            );
          }
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, text) => printed.add(text),
        ),
      );
      expect(printed, isEmpty);
    },
  );

  test('ambiguous top-level declarations are rejected before helper binding', () async {
    final declarations = {
      'class': 'class _Shared {}',
      'mixin': 'mixin _Shared {}',
      'enum': 'enum _Shared { value }',
      'extension': 'extension _Shared on String {}',
      'extension type': 'extension type _Shared(int value) {}',
      'generic alias': 'typedef _Shared = int;',
      'function alias': 'typedef int _Shared();',
      'class alias': 'class _Shared = Object with _Marker;',
      'function': 'int _Shared() => 1;',
      'getter': 'int get _Shared => 1;',
      'setter': 'set _Shared(int value) {}',
      'variable': 'final _Shared = 1;',
    };
    for (final first in declarations.entries) {
      for (final second in declarations.entries) {
        if ({first.key, second.key}.containsAll({'getter', 'setter'})) continue;
        final result = await _inspect(
          '$_validSource\nmixin _Marker {}\n${first.value}\n${second.value}',
        );
        expect(result, isA<InvalidPluginPackage>());
        expect(
          result.diagnostics.map((item) => item.code),
          contains('plugin.source.declaration_name_conflict'),
          reason: '${first.key} followed by ${second.key}',
        );
      }
    }
    final prefixConflict = await _inspect(
      "import 'dart:math' as _Shared;\n$_validSource\nclass _Shared {}",
    );
    expect(
      prefixConflict.diagnostics.map((item) => item.code),
      contains('plugin.source.declaration_name_conflict'),
    );
  });

  test('distinct helper bindings and a paired property preserve safe enum inspection', () async {
    final result = await _inspect('''
$_validSource
class _First { int get label => 1; }
mixin _Second { int get label => 2; }
enum _Third with _Second { value; final samples = <int>[1]; }
int _helper() => 3;
int get _property => 4;
set _property(int value) {}
set _otherProperty(int value) {}
int get _otherProperty => 5;
''');
    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('inspection type resolution cannot invoke enum or inherited author members', () async {
    const getter = "static get _Payload { print('AUTHOR_TYPE_LOOKUP'); return int; }";
    final declarations = [
      for (final literal in [
        '<_Payload>[]',
        '<_Payload>{}',
        '<String, _Payload>{}',
        '<String, List<_Payload>>{}',
        '<_Payload Function()>[]',
        '<(_Payload, int)>[]',
      ])
        'enum _Probe { value; final _items = $literal; $getter }',
      'enum _Probe { value(0); const _Probe(_Payload ignored); $getter }',
      'enum _Probe { value(0); const _Probe(this.field); final _Payload field; $getter }',
      'enum _Probe { value(null); const _Probe(_Payload callback()); $getter }',
      'enum _Probe { value; final (_Payload, int)? field = null; $getter }',
      'enum _Probe { value; T method<T extends _Payload>() => throw StateError("unused"); $getter }',
      'enum _Probe<T> { value<_Payload>(); const _Probe(); $getter }',
      '''
enum _Probe with _ProbeMixin { value; final _items = <_Payload>[]; }
mixin _ProbeMixin { get _Payload { print('AUTHOR_TYPE_LOOKUP'); return int; } }
''',
      'enum _Probe implements _Payload { value; $getter }',
      for (final name in ['List', 'Set', 'Map', 'int', 'double', 'bool', 'String', 'Null', 'num'])
        "enum _Probe { value; final _items = [1, 2.0, true, 'value', null]; static get $name { print('AUTHOR_TYPE_LOOKUP'); return Object; } }",
    ];
    final printed = <String>[];
    await runZoned(
      () async {
        for (final declaration in declarations) {
          final result = await _inspect('$_validSource\n$declaration');
          expect(result, isA<InvalidPluginPackage>());
          expect(
            result.diagnostics.map((item) => item.code),
            contains('plugin.source.declaration_initialization_forbidden'),
          );
        }
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, text) => printed.add(text),
      ),
    );
    expect(printed, isEmpty);
  });

  test('safe typed enum initialization and unrelated getters remain supported', () async {
    final result = await _inspect('''
$_validSource
class _Payload {}
mixin _Description { String get description => 'fixture'; }
enum _Typed with _Description {
  value(<int>[0]);
  const _Typed(this.numbers);
  final List<int> numbers;
  final _payloads = <_Payload>[];
  final _nested = <String, List<int>>{'fixture': <int>[1]};
  final _set = <int>{1, 2};
  static int get unused => 1;
}
enum _Callback {
  value(null);
  const _Callback(this.callback);
  final int Function(String)? callback;
}
''');
    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
  });

  test('safe private helpers and inert static literals remain inspectable', () async {
    final result = await _inspect('''
$_validSource
class _Helper {
  static const _values = [1, -2, true, null, 'literal'];
  final int value = 1;
  int read() => value;
}
mixin _Marker { static final value = 0; }
enum _Kind { one, two }
enum _Bound { low(0), high(10); const _Bound(this.value); final int value; }
extension _Length on String { int get doubled => length * 2; }
''');
    expect(result, isA<ValidPluginPackage>(), reason: _diagnostics(result));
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
    'generic required method': (
      _validSource.replaceFirst('getSearchSchema()', 'getSearchSchema<T>()'),
      'plugin.api.method_signature_invalid',
    ),
    'external required method': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();',
        'external Future<SourceSearchSchema> getSearchSchema();',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'static required method': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'static Future<SourceSearchSchema> getSearchSchema()',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'nullable required result': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'Future<SourceSearchSchema?> getSearchSchema()',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'covariant required argument': (
      _validSource.replaceFirst(
        'search(SourceSearchRequest request)',
        'search(covariant SourceSearchRequest request)',
      ),
      'plugin.api.method_signature_invalid',
    ),
    'optional home method has no input': (
      _validSource.replaceFirst(
        'Future<SourceSearchSchema> getSearchSchema()',
        'Future<SourceHome> getHome(SourceTitleId id) async => SourceHome(const []);\n'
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

List<PackageDiagnostic> _sourceDiagnostics(String source) {
  const profile = D4rtPluginApiV1Profile();
  return const D4rtPluginConformanceInspector().inspect(
    source,
    relativePath: 'entry.dart',
    apiAdapter: profile,
    runtimeBridgeIdentity: profile.bridgeForRuntime('d4rt')!,
    sdkSources: apiV1SdkSources,
  );
}

Future<PluginPackageInspection> _inspect(
  String source, {
  PluginApiAdapter apiAdapter = const D4rtPluginApiV1Profile(),
  PluginPackageReader? package,
}) {
  final api = PluginApiRegistry(adapters: [apiAdapter]);
  return PluginPackageInspector(
    manifestLoader: const PluginManifestLoader(parser: PluginManifestParser()),
    catalog: PluginProfileCatalog(
      apiRegistry: api,
      runtimeAdapters: PluginRuntimeAdapterRegistry([D4rtPluginAdapter()]),
    ),
  ).inspect(
    package ??
        MemoryPluginPackageReader(
          files: {
            pluginManifestPath: utf8.encode(
              jsonEncode({
                'manifestVersion': 1,
                'id': 'dev.example.conformance-fixture',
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

// Substitute only the package reader, while retaining the production inspector
// and D4rt source-loader failure boundary.
final class _UnreadableEntryReader implements PluginPackageReader {
  final PluginPackageReader _manifest = MemoryPluginPackageReader(
    files: {
      pluginManifestPath: utf8.encode(
        '{"manifestVersion":1,"id":"dev.example.conformance-fixture","name":"Conformance Fixture","version":"1.0.0","pluginApiVersion":1,"entry":"index.dart"}',
      ),
      'index.dart': const [],
    },
  );

  @override
  Future<List<PluginPackageEntry>> listEntries({required int maxEntries}) =>
      _manifest.listEntries(maxEntries: maxEntries);

  @override
  Future<List<int>> readBytes(String relativePath, {required int maxBytes}) {
    if (relativePath == pluginManifestPath) {
      return _manifest.readBytes(relativePath, maxBytes: maxBytes);
    }
    throw PluginPackageReadException(
      failure: PluginPackageReadFailure.io,
      relativePath: '/private/source-secret.dart',
      cause: StateError('private author source'),
    );
  }
}

final class _CompatibleApiAdapter implements PluginApiAdapter {
  const _CompatibleApiAdapter({
    this.runtimeProfileId = D4rtPluginApiV1Profile.bridgeProfileId,
    this.trustedSdkUri = 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart',
    this.advertisedMethodNames,
    this.advertisedOptionalMethods,
    this.advertisedHostOperations,
  });

  final String runtimeProfileId;
  final List<String>? advertisedMethodNames;
  final Set<String>? advertisedOptionalMethods;
  final Set<PluginHostOperation>? advertisedHostOperations;

  @override
  final String trustedSdkUri;

  static const _profile = D4rtPluginApiV1Profile();

  @override
  int get pluginApiVersion => _profile.pluginApiVersion;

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

const _validSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
