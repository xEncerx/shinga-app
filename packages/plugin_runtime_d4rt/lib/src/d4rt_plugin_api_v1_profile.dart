import 'package:d4rt/d4rt.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga_plugin_sdk/native_runtime.dart';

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
    'package:html/parser.dart',
    'package:html/dom.dart',
    const D4rtPluginApiV1Profile().trustedSdkUri,
  });
  static final Set<String> _requiredDirectImports = Set.unmodifiable({
    const D4rtPluginApiV1Profile().trustedSdkUri,
  });
  static const Map<String, SourceProviderContractMethod> _contractMethods = sourceProviderMethods;

  static final Set<String> _closedSdkTypes = {
    ...closedSourceModelsTypes,
    ...closedSourceContextTypes,
    ...closedSourceHttpTypes,
    ...closedSourceExceptionsTypes,
    ...closedSourceRuntimeInfoTypes,
    ...closedSourceSettingsExceptionTypes,
    ...closedSourceStorageExceptionTypes,
    ...closedStorageOperationTypes,
    ...closedLocaleTagTypes,
    ...closedLocalizedTextTypes,
  };

  /// Checks provider declarations against the generated parent SDK signatures.
  ///
  /// Inspection uses the already parsed author unit and never calls author code.
  /// Adapted sealed SDK bases remain closed to author inheritance because their
  /// constructors and validators rely on the native closed model.
  List<PackageDiagnostic> inspect({
    required SourceInspection authorUnit,
    required String relativePath,
  }) {
    const contracts = _contractMethods;

    final publicDeclarations = authorUnit.declarations.where((declaration) {
      return switch (declaration.kind) {
        SourceDeclarationKind.classType ||
        SourceDeclarationKind.function ||
        SourceDeclarationKind.enumType ||
        SourceDeclarationKind.mixin => !declaration.name!.startsWith('_'),
        SourceDeclarationKind.extension =>
          declaration.name == null || !declaration.name!.startsWith('_'),
        _ => true,
      };
    }).toList();
    final providers = publicDeclarations
        .whereType<SourceTypeDeclaration>()
        .where(
          (item) => item.kind == SourceDeclarationKind.classType && item.name == 'SourceProvider',
        )
        .toList();
    if (publicDeclarations.length != 1 || providers.length != 1) {
      return [_failure('plugin.api.provider_count_invalid', relativePath, authorUnit)];
    }
    final provider = providers.single;
    final diagnostics = <PackageDiagnostic>[];
    if (_inheritsClosedSdkType(authorUnit)) {
      diagnostics.add(_failure('plugin.api.closed_sdk_type_inheritance', relativePath, authorUnit));
    }
    final superclass = provider.superclass;
    if (!provider.modifiers.contains('final') ||
        provider.modifiers.contains('abstract') ||
        superclass == null ||
        superclass.name != 'SourceProviderBase' ||
        superclass.prefix != null ||
        superclass.hasTypeArguments ||
        provider.hasWithClause ||
        provider.hasImplementsClause) {
      diagnostics.add(_failure('plugin.api.provider_declaration_invalid', relativePath, provider));
    }
    final constructors = provider.members
        .whereType<SourceCallable>()
        .where((member) => member.kind == SourceDeclarationKind.constructor)
        .toList();
    if (constructors.length > 1 ||
        constructors.any(
          (constructor) =>
              constructor.name != null ||
              constructor.isFactory ||
              constructor.parameters.isNotEmpty,
        )) {
      diagnostics.add(_failure('plugin.api.constructor_invalid', relativePath, provider));
    }
    final methods = <String>{};
    for (final member in provider.members) {
      if (member.kind == SourceDeclarationKind.constructor) continue;
      if (member is! SourceCallable) {
        if (member is SourceVariables &&
            member.variables.every((variable) => variable.name.startsWith('_'))) {
          continue;
        }
        diagnostics.add(_failure('plugin.api.provider_member_forbidden', relativePath, member));
        continue;
      }
      final name = member.name!;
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
    bridgeRevision: 1,
    runtimeAdapterId: 'd4rt',
    runtimeProfileId: bridgeProfileId,
  );

  @override
  int get bridgeRevision => 1;

  @override
  String get trustedSdkUri => 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

  @override
  List<String> get methodNames => _methodNames;

  @override
  Set<String> get requiredMethodNames => _requiredMethodNames;

  @override
  Set<String> get optionalMethodNames => _optionalMethodNames;

  static final List<String> _methodNames = List.unmodifiable(sourceProviderMethods.keys);

  static final Set<String> _requiredMethodNames = Set.unmodifiable(
    sourceProviderMethods.entries
        .where((entry) => entry.value.isRequired)
        .map((entry) => entry.key),
  );
  static final Set<String> _optionalMethodNames = Set.unmodifiable(
    sourceProviderMethods.entries
        .where((entry) => !entry.value.isRequired)
        .map((entry) => entry.key),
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
    if (!sourceProviderAcceptsParams(method, params)) {
      throw const PluginApiValidationException();
    }
    return params;
  }

  @override
  Object? validateMethodResult(String method, Object? result) {
    if (!sourceProviderAcceptsResult(method, result) ||
        result is Uri &&
            (!SourceApiV1Validation.isRemoteUri(result) ||
                !SourceApiV1Validation.isBoundedText(
                  result.toString(),
                  SourceApiV1Limits.maxUrlBytes,
                ))) {
      throw const PluginApiValidationException();
    }
    return result;
  }
}

bool _isClosedSdkType(SourceType type) =>
    D4rtPluginApiV1Profile._closedSdkTypes.contains(type.name);

bool _inheritsClosedSdkType(SourceInspection unit) {
  for (final declaration in unit.declarations.whereType<SourceTypeDeclaration>()) {
    final inherits = switch (declaration.kind) {
      SourceDeclarationKind.classType =>
        (declaration.superclass != null && _isClosedSdkType(declaration.superclass!)) ||
            declaration.interfaces.any(_isClosedSdkType) ||
            declaration.mixins.any(_isClosedSdkType),
      SourceDeclarationKind.enumType =>
        declaration.interfaces.any(_isClosedSdkType) || declaration.mixins.any(_isClosedSdkType),
      SourceDeclarationKind.mixin => declaration.interfaces.any(_isClosedSdkType),
      _ => false,
    };
    if (inherits) return true;
  }
  return false;
}

bool _matchesMethod(SourceCallable author, SourceProviderContractMethod contract) {
  if (author.isStatic ||
      author.isGetter ||
      author.isSetter ||
      author.hasTypeParameters ||
      author.bodyKind == SourceBodyKind.empty ||
      author.isGenerator ||
      author.returnType?.canonicalName != contract.returnType) {
    return false;
  }
  final expected = contract.parameterTypes;
  final actual = author.parameters;
  if (actual.length != expected.length) return false;
  for (var index = 0; index < actual.length; index++) {
    final parameter = actual[index];
    if (parameter.kind != SourceParameterKind.requiredPositional ||
        parameter.name == null ||
        parameter.hasModifier ||
        parameter.isCovariant ||
        parameter.defaultValue != null ||
        parameter.isFunctionTyped ||
        parameter.type?.canonicalName != expected[index]) {
      return false;
    }
  }
  return true;
}

PackageDiagnostic _failure(String code, String path, SourceNode node) => PackageDiagnostic.error(
  code: code,
  message: 'Entry does not conform to the selected Plugin API profile.',
  relativePath: path,
  sourceSpan: PluginSourceSpan(offset: node.span.offset, length: node.span.length),
);
