import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:d4rt/d4rt.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/src/generated/sdk_source.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';

/// Composes the exact prerelease Plugin API-v1 contract with its D4rt bridge.
final class D4rtPluginApiV1Profile implements PluginApiAdapter {
  /// Creates the immutable exact API/runtime profile.
  const D4rtPluginApiV1Profile();

  /// The immutable D4rt bridge implementation identity for Plugin API v1.
  static const String bridgeProfileId = 'dev.shinga.plugin-api.v1.d4rt.v1';

  /// Direct author imports accepted by this exact runtime profile.
  Set<String> get allowedImports => _allowedImports;

  /// Trusted SDK declarations must be visible without a prefix or filter.
  Set<String> get requiredDirectImports => _requiredDirectImports;

  static final Set<String> _allowedImports = Set.unmodifiable({
    'dart:async',
    'dart:collection',
    'dart:convert',
    'dart:math',
    const D4rtPluginApiV1Profile().trustedSdkUri,
  });
  static final Set<String> _requiredDirectImports = Set.unmodifiable({
    const D4rtPluginApiV1Profile().trustedSdkUri,
  });
  static final Map<String, MethodDeclaration>? _contractMethods = _readContract();

  /// Rejects substituted SDK maps before the interpreter loads any declarations.
  bool acceptsSdkSources(Map<String, String> sdkSources) => identical(sdkSources, apiV1SdkSources);

  /// Checks provider declarations against signatures in the embedded SDK.
  ///
  /// Inspection uses the already parsed author unit and never calls author code.
  List<PackageDiagnostic> inspect(
    IntrospectionResult introspection, {
    required CompilationUnit authorUnit,
    required String relativePath,
  }) {
    final contracts = _contractMethods;
    if (contracts == null) {
      return [_failure('plugin.api.contract_unavailable', relativePath)];
    }
    final requiredFromSdk = contracts.entries
        .where((entry) => entry.value.body is EmptyFunctionBody)
        .map((entry) => entry.key)
        .toSet();
    if (contracts.length != methodNames.length ||
        !contracts.keys.toSet().containsAll(methodNames) ||
        requiredFromSdk.length != requiredMethodNames.length ||
        !requiredFromSdk.containsAll(requiredMethodNames)) {
      return [_failure('plugin.api.contract_unavailable', relativePath)];
    }

    final publicDeclarations = authorUnit.declarations.where((declaration) {
      return switch (declaration) {
        ClassDeclaration() => !declaration.namePart.typeName.lexeme.startsWith('_'),
        FunctionDeclaration() => !declaration.name.lexeme.startsWith('_'),
        EnumDeclaration() => !declaration.namePart.typeName.lexeme.startsWith('_'),
        MixinDeclaration() => !declaration.name.lexeme.startsWith('_'),
        ExtensionDeclaration() =>
          declaration.name == null || !declaration.name!.lexeme.startsWith('_'),
        _ => true,
      };
    }).toList();
    final providers = publicDeclarations
        .whereType<ClassDeclaration>()
        .where((item) => item.namePart.typeName.lexeme == 'SourceProvider')
        .toList();
    if (publicDeclarations.length != 1 || providers.length != 1) {
      return [_failure('plugin.api.provider_count_invalid', relativePath)];
    }
    final provider = providers.single;
    final diagnostics = <PackageDiagnostic>[];
    final loaded = introspection.classes.where((item) => item.name == 'SourceProvider').toList();
    final superclass = provider.extendsClause?.superclass;
    if (loaded.length != 1 ||
        loaded.single.isAbstract ||
        loaded.single.superTypes.length != 1 ||
        loaded.single.superTypes.single != 'SourceProviderBase' ||
        provider.finalKeyword == null ||
        provider.abstractKeyword != null ||
        superclass == null ||
        superclass.name.lexeme != 'SourceProviderBase' ||
        superclass.importPrefix != null ||
        superclass.typeArguments != null ||
        provider.withClause != null ||
        provider.implementsClause != null) {
      diagnostics.add(_failure('plugin.api.provider_declaration_invalid', relativePath));
    }
    final constructors = provider.body.members.whereType<ConstructorDeclaration>().toList();
    if (constructors.length > 1 ||
        constructors.any(
          (constructor) =>
              constructor.name != null ||
              constructor.factoryKeyword != null ||
              constructor.parameters.parameters.isNotEmpty,
        )) {
      diagnostics.add(_failure('plugin.api.constructor_invalid', relativePath));
    }
    final methods = <String>{};
    for (final member in provider.body.members) {
      if (member is ConstructorDeclaration) continue;
      if (member is! MethodDeclaration) {
        if (member is FieldDeclaration &&
            member.fields.variables.every((variable) => variable.name.lexeme.startsWith('_'))) {
          continue;
        }
        diagnostics.add(_failure('plugin.api.provider_member_forbidden', relativePath));
        continue;
      }
      final name = member.name.lexeme;
      if (name.startsWith('_')) continue;
      if (name == 'context' || name.startsWith(r'$')) {
        diagnostics.add(_failure('plugin.api.reserved_member_override', relativePath));
        continue;
      }
      final contract = contracts[name];
      if (contract == null || !methods.add(name)) {
        diagnostics.add(_failure('plugin.api.provider_member_forbidden', relativePath));
      } else if (!_matchesMethod(member, contract)) {
        diagnostics.add(_failure('plugin.api.method_signature_invalid', relativePath));
      }
    }
    for (final name in requiredMethodNames) {
      if (!methods.contains(name)) {
        diagnostics.add(_failure('plugin.api.method_missing', relativePath));
      }
    }
    return diagnostics;
  }

  static final PluginRuntimeBridgeIdentity _bridge = PluginRuntimeBridgeIdentity(
    pluginApiVersion: 1,
    runtimeAdapterId: 'd4rt',
    runtimeProfileId: bridgeProfileId,
  );

  @override
  int get pluginApiVersion => 1;

  @override
  int get wireProtocolVersion => 1;

  @override
  String get trustedSdkUri => 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

  @override
  List<String> get methodNames => SourceApiV1Codec.methodNames;

  @override
  Set<String> get requiredMethodNames => const {'getSearchSchema', 'search', 'getTitle'};

  @override
  Set<String> get optionalMethodNames => const {'getHome', 'getInitialReadUrl'};

  @override
  Set<String> get capabilities => const {'settings.read', 'storage', 'logger', 'runtime.info'};

  @override
  Set<PluginHostOperation> get hostOperations => const {
    PluginHostOperation.settingsGet,
    PluginHostOperation.runtimeInfo,
    PluginHostOperation.storageGet,
    PluginHostOperation.storageSet,
    PluginHostOperation.storageRemove,
    PluginHostOperation.storageHas,
    PluginHostOperation.storageBatch,
    PluginHostOperation.loggerWrite,
  };

  @override
  PluginRuntimeBridgeIdentity? bridgeForRuntime(String runtimeAdapterId) {
    return runtimeAdapterId == _bridge.runtimeAdapterId ? _bridge : null;
  }

  @override
  Object? validateMethodParams(String method, Object? params) {
    try {
      return SourceApiV1Codec.canonicalizeMethodParams(method, params);
    } on SourceApiV1CodecException {
      throw const PluginApiValidationException();
    }
  }

  @override
  Object? validateMethodResult(String method, Object? result) {
    try {
      return SourceApiV1Codec.canonicalizeMethodResult(method, result);
    } on SourceApiV1CodecException {
      throw const PluginApiValidationException();
    }
  }
}

Map<String, MethodDeclaration>? _readContract() {
  const baseUri = 'package:shinga_plugin_sdk/src/source_context.dart';
  final baseSource = apiV1SdkSources[baseUri];
  if (baseSource == null) return null;
  final parsed = parseString(
    content: baseSource,
    featureSet: FeatureSet.latestLanguageVersion(),
    throwIfDiagnostics: false,
  );
  if (parsed.errors.isNotEmpty) return null;
  final bases = parsed.unit.declarations
      .whereType<ClassDeclaration>()
      .where((item) => item.namePart.typeName.lexeme == 'SourceProviderBase')
      .toList();
  if (bases.length != 1) return null;
  final contracts = <String, MethodDeclaration>{};
  for (final member in bases.single.body.members.whereType<MethodDeclaration>()) {
    if (member.isGetter || member.isSetter || member.isStatic) continue;
    if (contracts.containsKey(member.name.lexeme)) return null;
    contracts[member.name.lexeme] = member;
  }
  return Map.unmodifiable(contracts);
}

bool _matchesMethod(MethodDeclaration author, MethodDeclaration contract) {
  if (author.isStatic ||
      author.isGetter ||
      author.isSetter ||
      author.body.star != null ||
      !_sameContractType(author.returnType, contract.returnType)) {
    return false;
  }
  final expected = contract.parameters?.parameters ?? const <FormalParameter>[];
  final actual = author.parameters?.parameters ?? const <FormalParameter>[];
  if (actual.length != expected.length) return false;
  for (var index = 0; index < actual.length; index++) {
    final parameter = actual[index];
    final baseParameter = expected[index];
    if (!parameter.isRequiredPositional ||
        !baseParameter.isRequiredPositional ||
        parameter.name == null ||
        parameter.constFinalOrVarKeyword != null ||
        parameter.covariantKeyword != null ||
        parameter.defaultClause != null ||
        parameter.functionTypedSuffix != null ||
        !_sameContractType(parameter.type, baseParameter.type)) {
      return false;
    }
  }
  return true;
}

bool _sameContractType(TypeAnnotation? author, TypeAnnotation? contract) {
  if (author is! NamedType ||
      contract is! NamedType ||
      author.name.lexeme != contract.name.lexeme ||
      author.importPrefix != null ||
      author.question != null ||
      contract.importPrefix != null ||
      contract.question != null) {
    return false;
  }
  final authorArgs = author.typeArguments?.arguments ?? const <TypeAnnotation>[];
  final contractArgs = contract.typeArguments?.arguments ?? const <TypeAnnotation>[];
  if (authorArgs.length != contractArgs.length) return false;
  for (var index = 0; index < authorArgs.length; index++) {
    if (!_sameContractType(authorArgs[index], contractArgs[index])) return false;
  }
  return true;
}

PackageDiagnostic _failure(String code, String path) => PackageDiagnostic.error(
  code: code,
  message: 'Entry does not conform to the selected Plugin API profile.',
  relativePath: path,
);
