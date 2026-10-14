import 'dart:convert';
import 'dart:io';
import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// Generates parent-derived descriptors and the embedded interpreter libraries.
///
/// `--check` compares both outputs without requiring an existing contract input.
Future<void> main(List<String> arguments) async {
  if (arguments.length > 1 || (arguments.isNotEmpty && arguments.single != '--check')) {
    stderr.writeln('Usage: dart run tool/generate_sdk_source.dart [--check]');
    exitCode = 64;
    return;
  }
  final packageRoot = File.fromUri(Platform.script).parent.parent;
  final workspacePackages = packageRoot.parent;
  const trustedSdkUri = 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
  const contractUri = 'package:shinga_plugin_sdk/src/generated/source_provider_contract.dart';
  final contextFile = File.fromUri(
    workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_context.dart'),
  );
  final methods = _readProviderMethods(await contextFile.readAsString());
  final contractFile = File.fromUri(
    workspacePackages.uri.resolve(
      'shinga_plugin_sdk/lib/src/generated/source_provider_contract.dart',
    ),
  );
  final contractSource = await _formatSource(contractFile, _contractSource(methods));
  final sources = <String, File>{
    'package:plugin_protocol/plugin_http.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/plugin_http.dart'),
    ),
    'package:plugin_protocol/plugin_limits.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/plugin_limits.dart'),
    ),
    'package:plugin_protocol/plugin_storage.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/plugin_storage.dart'),
    ),
    'package:plugin_protocol/plugin_values.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/plugin_values.dart'),
    ),
    'package:plugin_protocol/src/common/json_value.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/src/common/json_value.dart'),
    ),
    'package:plugin_protocol/src/localization/locale_tag.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/src/localization/locale_tag.dart'),
    ),
    'package:plugin_protocol/src/localization/localized_text.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/src/localization/localized_text.dart'),
    ),
    'package:plugin_protocol/src/runtime/bounded_json_codec.dart': File.fromUri(
      packageRoot.uri.resolve('lib/src/interpreted_bounded_json.dart'),
    ),
    'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart': File.fromUri(
      workspacePackages.uri.resolve('plugin_protocol/lib/src/runtime/plugin_protocol_limits.dart'),
    ),
    'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart': File.fromUri(
      workspacePackages.uri.resolve(
        'plugin_protocol/lib/src/runtime/plugin_protocol_exception.dart',
      ),
    ),
    trustedSdkUri: File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/shinga_plugin_sdk.dart'),
    ),
    'package:shinga_plugin_sdk/source_api_v1_codec.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/source_api_v1_codec.dart'),
    ),
    contractUri: contractFile,
    'package:shinga_plugin_sdk/src/source_context.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_context.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_http.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_http.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_settings.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_settings.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_storage.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_storage.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_logger.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_logger.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_runtime_info.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_runtime_info.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_settings_exception.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_settings_exception.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_storage_exception.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_storage_exception.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_exceptions.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_exceptions.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_models.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_models.dart'),
    ),
    'package:shinga_plugin_sdk/src/source_api_v1_limits.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/source_api_v1_limits.dart'),
    ),
    'package:shinga_plugin_sdk/src/storage_operation.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/storage_operation.dart'),
    ),
    'package:shinga_plugin_sdk/src/taxonomy.dart': File.fromUri(
      workspacePackages.uri.resolve('shinga_plugin_sdk/lib/src/taxonomy.dart'),
    ),
  };
  final target = File.fromUri(packageRoot.uri.resolve('lib/src/generated/sdk_source.dart'));
  final dispatcher = await _formatSource(
    File.fromUri(packageRoot.uri.resolve('lib/src/generated/dispatcher.dart')),
    _dispatcherSource(trustedSdkUri, methods),
  );
  final output = StringBuffer()
    ..writeln('// Generated by tool/generate_sdk_source.dart. Do not edit.')
    ..writeln('// ignore_for_file: prefer_single_quotes, public_member_api_docs')
    ..writeln()
    ..writeln("const String apiV1AuthorUri = 'package:shinga_plugin_author/index.dart';")
    ..writeln("const String apiV1DispatcherUri = 'package:shinga_plugin_runtime/dispatcher.dart';")
    ..writeln("const String apiV1DispatcherFunction = '__shingaDispatch';")
    ..writeln()
    ..writeln('const Map<String, String> apiV1SdkSources = {');
  final closedAbstractSdkTypes = <String>{};
  final entries = sources.entries.toList()..sort((left, right) => left.key.compareTo(right.key));
  for (final entry in entries) {
    if (entry.key != contractUri && !entry.value.existsSync()) {
      stderr.writeln('Missing generation input: ${entry.value.path}');
      exitCode = 1;
      return;
    }
    var source = entry.key == contractUri ? contractSource : await entry.value.readAsString();
    if (entry.key == 'package:shinga_plugin_sdk/src/source_context.dart') {
      // D4rt resolves registered native functions as globals; an `external`
      // Dart declaration would shadow that registration with an empty body.
      const declaration = 'external Object? __shingaHost(String operation, Object? payload);';
      if (declaration.allMatches(source).length != 1) {
        throw const FormatException('Expected exactly one external host declaration.');
      }
      source = source.replaceFirst(declaration, '');
    }
    if (entry.key == 'package:plugin_protocol/src/runtime/bounded_json_codec.dart') {
      const declaration =
          'external Object? __shingaBoundedJson(String operation, List<Object?> arguments);';
      if (declaration.allMatches(source).length != 1) {
        throw const FormatException('Expected exactly one external bounded-codec declaration.');
      }
      source = source.replaceFirst(declaration, '');
    }
    if (entry.key == 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart') {
      source = _delegateUtf8Counter(source);
    }
    source = _explicitAbstractSealedClasses(source, closedAbstractSdkTypes);
    // Use the same executable, language version and analysis options as the
    // later repository formatter. Whitespace-only input formatting cannot
    // invalidate embedded sources, while substantive edits still must regenerate.
    source = await _formatSource(entry.value, source);
    output
      ..writeln('  ${_dartString(entry.key)}:')
      ..writeln('      ${_dartString(source)},');
  }
  output
    ..writeln('  apiV1DispatcherUri:')
    ..writeln('      ${_dartString(dispatcher)},')
    ..writeln('};')
    ..writeln();
  // Preserve native closure at author admission when D4rt needs an explicit
  // abstract modifier. Derive this boundary from the same declarations rewritten.
  final closedNames = closedAbstractSdkTypes.toList()..sort();
  output
    ..writeln('const Set<String> apiV1ClosedAbstractSdkTypes = {')
    ..writeln(closedNames.map((name) => '  ${_dartString(name)},').join('\n'))
    ..writeln('};');

  final generated = await _formatSource(target, output.toString());
  if (arguments.isNotEmpty) {
    if (!target.existsSync() ||
        await target.readAsString() != generated ||
        !contractFile.existsSync() ||
        await contractFile.readAsString() != contractSource) {
      stderr.writeln('Generated D4rt source is stale.');
      exitCode = 1;
    }
    return;
  }
  await contractFile.parent.create(recursive: true);
  await contractFile.writeAsString(contractSource);
  await target.parent.create(recursive: true);
  await target.writeAsString(generated);
}

Future<String> _formatSource(File file, String source) async {
  final process = await Process.start(Platform.resolvedExecutable, [
    'format',
    '--output=show',
    '--summary=none',
    '--stdin-name=${file.path}',
  ]);
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(source);
  await process.stdin.close();
  final status = await process.exitCode;
  final formatted = await output;
  final diagnostics = await errors;
  if (status != 0) {
    throw ProcessException(Platform.resolvedExecutable, ['format', file.path], diagnostics, status);
  }
  return formatted;
}

String _dartString(String value) => jsonEncode(value).replaceAll(r'$', r'\$');

String _dispatcherSource(String trustedSdkUri, List<MethodDeclaration> methods) =>
    '''
import 'package:shinga_plugin_author/index.dart' as author;
import '$trustedSdkUri';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';

Future<Object?> __shingaDispatch(String method, Object? params) async {
  final provider = author.SourceProvider();
  try {
    switch (method) {
${_dispatcherCases(methods)}
      default:
        return const {'kind': 'failure', 'category': 'protocolViolation', 'code': 'api.method_unknown'};
    }
  } on SourceUnsupportedException {
    return const {'kind': 'failure', 'category': 'pluginException', 'code': 'source.unsupported'};
  } on SourceNotFoundException {
    return const {'kind': 'failure', 'category': 'pluginException', 'code': 'source.not_found'};
  } on SourceInvalidRequestException {
    return const {'kind': 'failure', 'category': 'pluginException', 'code': 'source.invalid_request'};
  } on SourceTemporarilyUnavailableException {
    return const {'kind': 'failure', 'category': 'pluginException', 'code': 'source.temporarily_unavailable'};
  } on SourceRateLimitedException {
    return const {'kind': 'failure', 'category': 'pluginException', 'code': 'source.rate_limited'};
  } on SourceApiV1CodecException {
    return const {'kind': 'failure', 'category': 'protocolViolation', 'code': 'api.result_invalid'};
  } catch (_) {
    return const {'kind': 'failure', 'category': 'pluginException', 'code': 'plugin.exception'};
  }
}
''';

// D4rt does not infer abstractness from Dart's sealed modifier. Record each
// adapted native sealed base so the profile preserves its closed author boundary.
String _explicitAbstractSealedClasses(String source, Set<String> closedTypes) {
  var adapted = source;
  final unit = parseString(content: source, featureSet: FeatureSet.latestLanguageVersion()).unit;
  for (final owner in unit.declarations.whereType<ClassDeclaration>().toList().reversed) {
    final sealed = owner.sealedKeyword;
    if (sealed != null &&
        owner.body.members.whereType<MethodDeclaration>().any(
          (method) => method.body is EmptyFunctionBody,
        )) {
      final name = owner.namePart.typeName.lexeme;
      if (!name.startsWith('_')) closedTypes.add(name);
      adapted = adapted.replaceRange(sealed.offset, sealed.end, 'abstract');
    }
  }
  return adapted;
}

String _delegateUtf8Counter(String source) {
  final unit = parseString(content: source, featureSet: FeatureSet.latestLanguageVersion()).unit;
  final owner = unit.declarations.whereType<ClassDeclaration>().singleWhere(
    (declaration) => declaration.namePart.typeName.lexeme == 'SourceApiV1Validation',
  );
  final method = owner.body.members.whereType<MethodDeclaration>().singleWhere(
    (method) => method.isStatic && method.name.lexeme == 'utf8Bytes',
  );
  final delegated = source.replaceRange(
    method.body.offset,
    method.body.end,
    '{ if (!_nonAscii.hasMatch(value)) return value.length; return _nativeUtf8Bytes(value); }',
  );
  return '''
$delegated

// Worker-native delegation to the same SDK byte counter, not another rule.
int _nativeUtf8Bytes(String value) {
  final result = __shingaBoundedJson('utf8', [value])! as Map<Object?, Object?>;
  return result['value']! as int;
}
''';
}

List<MethodDeclaration> _readProviderMethods(String source) {
  final parsed = parseString(
    content: source,
    featureSet: FeatureSet.latestLanguageVersion(),
  );
  final parent = parsed.unit.declarations.whereType<ClassDeclaration>().singleWhere(
    (declaration) => declaration.namePart.typeName.lexeme == 'SourceProviderBase',
  );
  return parent.body.members
      .whereType<MethodDeclaration>()
      .where((method) => !method.isGetter && !method.isSetter && !method.isStatic)
      .map((method) {
        if (method.typeParameters != null || method.body.star != null) {
          throw const FormatException('Provider methods cannot be generic or generators.');
        }
        return method;
      })
      .toList(growable: false);
}

String _typeSource(TypeAnnotation? type) {
  if (type is! NamedType || type.importPrefix != null || type.question != null) {
    throw const FormatException('Provider contract requires named non-nullable types.');
  }
  final arguments = type.typeArguments?.arguments ?? const <TypeAnnotation>[];
  return '${type.name.lexeme}${arguments.isEmpty ? '' : '<${arguments.map(_typeSource).join(',')}>'}';
}

String _resultType(MethodDeclaration method) {
  final type = method.returnType;
  if (type is! NamedType || type.name.lexeme != 'Future') {
    throw const FormatException('Provider methods must return a typed Future.');
  }
  return _typeSource(type.typeArguments!.arguments.single);
}

List<String> _parameterTypes(MethodDeclaration method) {
  final parameters = method.parameters?.parameters ?? const <FormalParameter>[];
  if (parameters.length > 1 || parameters.any((parameter) => !parameter.isRequiredPositional)) {
    throw const FormatException('Provider methods require zero or one positional input.');
  }
  return parameters.map((parameter) => _typeSource(parameter.type)).toList(growable: false);
}

String _valueKind(String type) {
  final name = type.startsWith('Source') ? type.substring(6) : type;
  return '${name[0].toLowerCase()}${name.substring(1)}';
}

String _quotedType(String type) => "'$type'";

String _contractSource(List<MethodDeclaration> methods) {
  final kinds = <String>{'none'};
  for (final method in methods) {
    kinds
      ..addAll(_parameterTypes(method).map(_valueKind))
      ..add(_valueKind(_resultType(method)));
  }
  final output = StringBuffer()
    ..writeln('// Generated from SourceProviderBase by tool/generate_sdk_source.dart.')
    ..writeln()
    ..writeln('/// Structural value categories used by the source method codecs.')
    ..writeln('enum SourceProviderValueKind {');
  for (final kind in kinds) {
    output
      ..writeln('  /// The `$kind` contract value.')
      ..writeln('  $kind,');
  }
  output
    ..writeln('}')
    ..writeln()
    ..writeln('/// Parent-derived source method identities and signature descriptors.')
    ..writeln('enum SourceProviderMethod {');
  for (final (index, method) in methods.indexed) {
    final name = method.name.lexeme;
    final parameters = _parameterTypes(method);
    output
      ..writeln('  /// The `$name` declaration in SourceProviderBase.')
      ..writeln('  $name(')
      ..writeln("    '$name',")
      ..writeln('    ${method.body is EmptyFunctionBody},')
      ..writeln(
        '    SourceProviderValueKind.${parameters.isEmpty ? 'none' : _valueKind(parameters.single)},',
      )
      ..writeln('    SourceProviderValueKind.${_valueKind(_resultType(method))},')
      ..writeln("    '${_typeSource(method.returnType)}',")
      ..writeln('    [${parameters.map(_quotedType).join(', ')}],')
      ..writeln('  )${index == methods.length - 1 ? ';' : ','}')
      ..writeln();
  }
  output
    ..writeln('  const SourceProviderMethod(')
    ..writeln('    this.id,')
    ..writeln('    this.isRequired,')
    ..writeln('    this.parameterKind,')
    ..writeln('    this.resultKind,')
    ..writeln('    this.returnType,')
    ..writeln('    this.parameterTypes,')
    ..writeln('  );')
    ..writeln()
    ..writeln('  /// The exact parent method identity.')
    ..writeln('  final String id;')
    ..writeln()
    ..writeln('  /// Whether the parent declaration requires an author implementation.')
    ..writeln('  final bool isRequired;')
    ..writeln()
    ..writeln('  /// The structural input selected by the parent signature.')
    ..writeln('  final SourceProviderValueKind parameterKind;')
    ..writeln()
    ..writeln('  /// The structural output selected by the parent signature.')
    ..writeln('  final SourceProviderValueKind resultKind;')
    ..writeln()
    ..writeln('  /// The canonical parent return type.')
    ..writeln('  final String returnType;')
    ..writeln()
    ..writeln('  /// The immutable canonical parent parameter types.')
    ..writeln('  final List<String> parameterTypes;')
    ..writeln()
    ..writeln('  /// Resolves an exact parent method identity.')
    ..writeln('  static SourceProviderMethod? fromId(String id) {')
    ..writeln('    for (final method in values) {')
    ..writeln('      if (method.id == id) return method;')
    ..writeln('    }')
    ..writeln('    return null;')
    ..writeln('  }')
    ..writeln('}');
  return output.toString();
}

String _dispatcherCases(List<MethodDeclaration> methods) {
  final output = StringBuffer();
  for (final method in methods) {
    final name = method.name.lexeme;
    final parameters = _parameterTypes(method);
    final argument = parameters.isEmpty
        ? ''
        : 'SourceApiV1Codec.decodeMethodParams(method, params) as ${parameters.single}';
    output
      ..writeln("      case '$name':")
      ..writeln('        final result = await provider.$name($argument);')
      ..writeln(
        "        return {'kind': 'success', 'value': SourceApiV1Codec.encodeMethodResult(method, result)};",
      );
  }
  return output.toString();
}
