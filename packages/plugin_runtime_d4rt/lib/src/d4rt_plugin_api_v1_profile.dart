import 'package:analyzer/dart/ast/ast.dart';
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
  static final Map<String, SourceProviderMethod> _contractMethods = Map.unmodifiable({
    for (final method in SourceProviderMethod.values) method.id: method,
  });

  /// Rejects substituted SDK maps before the interpreter loads any declarations.
  bool acceptsSdkSources(Map<String, String> sdkSources) => identical(sdkSources, apiV1SdkSources);

  /// Checks provider declarations against the generated parent SDK signatures.
  ///
  /// Inspection uses the already parsed author unit and never calls author code.
  /// Adapted sealed SDK bases remain closed to author inheritance because their
  /// constructors and validators rely on the native closed model.
  List<PackageDiagnostic> inspect({
    required CompilationUnit authorUnit,
    required String relativePath,
  }) {
    final contracts = _contractMethods;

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
      return [_failure('plugin.api.provider_count_invalid', relativePath, authorUnit)];
    }
    final provider = providers.single;
    final diagnostics = <PackageDiagnostic>[];
    if (_inheritsClosedSdkType(authorUnit)) {
      diagnostics.add(_failure('plugin.api.closed_sdk_type_inheritance', relativePath, authorUnit));
    }
    final superclass = provider.extendsClause?.superclass;
    if (provider.finalKeyword == null ||
        provider.abstractKeyword != null ||
        superclass == null ||
        superclass.name.lexeme != 'SourceProviderBase' ||
        superclass.importPrefix != null ||
        superclass.typeArguments != null ||
        provider.withClause != null ||
        provider.implementsClause != null) {
      diagnostics.add(_failure('plugin.api.provider_declaration_invalid', relativePath, provider));
    }
    final constructors = provider.body.members.whereType<ConstructorDeclaration>().toList();
    if (constructors.length > 1 ||
        constructors.any(
          (constructor) =>
              constructor.name != null ||
              constructor.factoryKeyword != null ||
              constructor.parameters.parameters.isNotEmpty,
        )) {
      diagnostics.add(_failure('plugin.api.constructor_invalid', relativePath, provider));
    }
    final methods = <String>{};
    for (final member in provider.body.members) {
      if (member is ConstructorDeclaration) continue;
      if (member is! MethodDeclaration) {
        if (member is FieldDeclaration &&
            member.fields.variables.every((variable) => variable.name.lexeme.startsWith('_'))) {
          continue;
        }
        diagnostics.add(_failure('plugin.api.provider_member_forbidden', relativePath, member));
        continue;
      }
      final name = member.name.lexeme;
      if (name.startsWith('_')) continue;
      if (name == 'context' || name.startsWith(r'$')) {
        diagnostics.add(_failure('plugin.api.reserved_member_override', relativePath, member));
        continue;
      }
      final contract = contracts[name];
      if (contract == null || !methods.add(name)) {
        diagnostics.add(_failure('plugin.api.provider_member_forbidden', relativePath, member));
      } else if (!_matchesMethod(member, contract)) {
        diagnostics.add(_failure('plugin.api.method_signature_invalid', relativePath, member));
      }
    }
    for (final name in requiredMethodNames) {
      if (!methods.contains(name)) {
        diagnostics.add(_failure('plugin.api.method_missing', relativePath, provider));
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
  String get trustedSdkUri => 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

  @override
  List<String> get methodNames => SourceApiV1Codec.methodNames;

  @override
  Set<String> get requiredMethodNames => _requiredMethodNames;

  @override
  Set<String> get optionalMethodNames => _optionalMethodNames;

  static final Set<String> _requiredMethodNames = Set.unmodifiable(
    SourceProviderMethod.values.where((method) => method.isRequired).map((method) => method.id),
  );
  static final Set<String> _optionalMethodNames = Set.unmodifiable(
    SourceProviderMethod.values.where((method) => !method.isRequired).map((method) => method.id),
  );

  @override
  Set<String> get capabilities => const {
    'settings.read',
    'storage',
    'http',
    'logger',
    'runtime.info',
  };

  @override
  Set<PluginHostOperation> get hostOperations => const {
    PluginHostOperation.settingsGet,
    PluginHostOperation.runtimeInfo,
    PluginHostOperation.storageGet,
    PluginHostOperation.storageSet,
    PluginHostOperation.storageRemove,
    PluginHostOperation.storageHas,
    PluginHostOperation.storageBatch,
    PluginHostOperation.httpSend,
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

bool _isClosedSdkType(NamedType type) => apiV1ClosedAbstractSdkTypes.contains(type.name.lexeme);

bool _inheritsClosedSdkType(CompilationUnit unit) {
  for (final declaration in unit.declarations) {
    final inherits = switch (declaration) {
      ClassDeclaration() =>
        (declaration.extendsClause != null &&
                _isClosedSdkType(declaration.extendsClause!.superclass)) ||
            (declaration.implementsClause?.interfaces.any(_isClosedSdkType) ?? false) ||
            (declaration.withClause?.mixinTypes.any(_isClosedSdkType) ?? false),
      EnumDeclaration() =>
        (declaration.implementsClause?.interfaces.any(_isClosedSdkType) ?? false) ||
            (declaration.withClause?.mixinTypes.any(_isClosedSdkType) ?? false),
      MixinDeclaration() => declaration.implementsClause?.interfaces.any(_isClosedSdkType) ?? false,
      _ => false,
    };
    if (inherits) return true;
  }
  return false;
}

bool _matchesMethod(MethodDeclaration author, SourceProviderMethod contract) {
  if (author.isStatic ||
      author.isGetter ||
      author.isSetter ||
      author.typeParameters != null ||
      author.body is EmptyFunctionBody ||
      author.body.star != null ||
      _contractType(author.returnType) != contract.returnType) {
    return false;
  }
  final expected = contract.parameterTypes;
  final actual = author.parameters?.parameters ?? const <FormalParameter>[];
  if (actual.length != expected.length) return false;
  for (var index = 0; index < actual.length; index++) {
    final parameter = actual[index];
    if (!parameter.isRequiredPositional ||
        parameter.name == null ||
        parameter.constFinalOrVarKeyword != null ||
        parameter.covariantKeyword != null ||
        parameter.defaultClause != null ||
        parameter.functionTypedSuffix != null ||
        _contractType(parameter.type) != expected[index]) {
      return false;
    }
  }
  return true;
}

String? _contractType(TypeAnnotation? type) {
  if (type is! NamedType || type.importPrefix != null || type.question != null) return null;
  final arguments = type.typeArguments?.arguments ?? const <TypeAnnotation>[];
  final types = <String>[];
  for (final argument in arguments) {
    final name = _contractType(argument);
    if (name == null) return null;
    types.add(name);
  }
  return '${type.name.lexeme}${types.isEmpty ? '' : '<${types.join(',')}>'}';
}

PackageDiagnostic _failure(String code, String path, AstNode node) => PackageDiagnostic.error(
  code: code,
  message: 'Entry does not conform to the selected Plugin API profile.',
  relativePath: path,
  sourceSpan: PluginSourceSpan(offset: node.offset, length: node.length),
);
