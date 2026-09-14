import 'package:plugin_runtime_d4rt/plugin_runtime_d4rt.dart';
import 'package:test/test.dart';

void main() {
  const validator = D4rtPluginConformanceValidator();

  test('accepts exact provider shape and the complete import allowlist', () {
    const source = '''
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
  String _helper() => jsonEncode(HashMap<String, Object?>());
}
''';

    expect(validator.validate(source, relativePath: 'src/index.dart'), isEmpty);
  });

  for (final fixture in <String, String>{
    'missing provider': _validSource.replaceFirst('SourceProvider', '_SourceProvider'),
    'second public declaration': '$_validSource\nvoid visible() {}',
    'wrong direct base': _validSource.replaceFirst('SourceProviderBase', 'Object'),
    'non-final provider': _validSource.replaceFirst('final class', 'class'),
    'named constructor': _validSource.replaceFirst(
      'final class SourceProvider extends SourceProviderBase {',
      'final class SourceProvider extends SourceProviderBase { SourceProvider.named();',
    ),
    'missing required method': _validSource.replaceFirst(
      'Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();',
      '',
    ),
    'optional positional parameter': _validSource.replaceFirst(
      'search(SourceSearchRequest request)',
      'search([SourceSearchRequest? request])',
    ),
    'named parameter': _validSource.replaceFirst(
      'getTitle(SourceTitleId id)',
      'getTitle({required SourceTitleId id})',
    ),
    'async star': _validSource.replaceFirst(
      'search(SourceSearchRequest request) async',
      'search(SourceSearchRequest request) async*',
    ),
    'context override': _validSource.replaceFirst(
      'final class SourceProvider extends SourceProviderBase {',
      'final class SourceProvider extends SourceProviderBase { SourceContext get context => const SourceContext();',
    ),
    'forbidden package import': _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'package:other/other.dart';",
    ),
    'file import': _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart'; import 'helper.dart';",
    ),
    'export directive': _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart'; export 'dart:async';",
    ),
    'part directive': _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart'; part 'helper.dart';",
    ),
    'conditional import': _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart' if (dart.library.io) 'dart:io';",
    ),
    'deferred import': _validSource.replaceFirst(
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';",
      "import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart' deferred as sdk;",
    ),
  }.entries) {
    test('rejects ${fixture.key}', () {
      expect(
        validator.validate(fixture.value, relativePath: 'index.dart'),
        isNotEmpty,
      );
    });
  }
}

const _validSource = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: const []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
''';
