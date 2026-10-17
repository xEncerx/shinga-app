import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart' as analyzer_error;
import 'package:d4rt/d4rt.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_plugin_api_v1_profile.dart';

/// Inspects Dart source through generic safety and one exact D4rt API profile.
final class D4rtPluginConformanceInspector {
  /// Creates the stateless D4rt conformance inspector.
  const D4rtPluginConformanceInspector();

  /// Inspects [source] without executing author initialization or provider methods.
  List<PackageDiagnostic> inspect(
    String source, {
    required String relativePath,
    required PluginApiAdapter apiAdapter,
    required PluginRuntimeBridgeIdentity runtimeBridgeIdentity,
    required Map<String, String> sdkSources,
  }) {
    final profile = _exactProfile(
      apiAdapter,
      runtimeBridgeIdentity: runtimeBridgeIdentity,
    );
    if (profile == null) {
      return [
        _error(
          'plugin.api.bridge_unavailable',
          'No exact D4rt profile is available for this Plugin API.',
          relativePath,
        ),
      ];
    }
    if (!profile.acceptsSdkSources(sdkSources)) {
      return [
        _error(
          'plugin.api.contract_unavailable',
          'The selected trusted SDK is unavailable.',
          relativePath,
        ),
      ];
    }
    final safety = _DartSourceSafetyPreflight(
      allowedImports: profile.allowedImports,
      requiredDirectImports: profile.requiredDirectImports,
    ).inspect(source, relativePath: relativePath);
    if (safety.diagnostics.isNotEmpty) return safety.diagnostics;

    final contractDiagnostics = profile.inspect(
      authorUnit: safety.unit!,
      relativePath: relativePath,
    );
    if (contractDiagnostics.isNotEmpty) return contractDiagnostics;

    try {
      D4rt().analyze(source: source, sources: sdkSources);
    } on SourceCodeException {
      return [
        _error(
          'plugin.source.invalid_dart',
          'Entry could not be parsed or loaded by the selected Dart runtime.',
          relativePath,
        ),
      ];
    } on Object {
      return [
        _error(
          'plugin.source.analysis_failed',
          'Entry could not be inspected safely by the selected Dart runtime.',
          relativePath,
        ),
      ];
    }
    return const [];
  }
}

D4rtPluginApiV1Profile? _exactProfile(
  PluginApiAdapter apiAdapter, {
  required PluginRuntimeBridgeIdentity runtimeBridgeIdentity,
}) {
  final profile = switch ((
    apiAdapter.pluginApiVersion,
    runtimeBridgeIdentity.pluginApiVersion,
    runtimeBridgeIdentity.runtimeAdapterId,
    runtimeBridgeIdentity.runtimeProfileId,
  )) {
    (1, 1, 'd4rt', D4rtPluginApiV1Profile.bridgeProfileId) => const D4rtPluginApiV1Profile(),
    _ => null,
  };
  if (profile == null) return null;

  final selectedBridge = apiAdapter.bridgeForRuntime(runtimeBridgeIdentity.runtimeAdapterId);
  if (selectedBridge == null ||
      selectedBridge.pluginApiVersion != runtimeBridgeIdentity.pluginApiVersion ||
      selectedBridge.runtimeAdapterId != runtimeBridgeIdentity.runtimeAdapterId ||
      selectedBridge.runtimeProfileId != runtimeBridgeIdentity.runtimeProfileId ||
      apiAdapter.trustedSdkUri != profile.trustedSdkUri ||
      !_sameSet(apiAdapter.requiredMethodNames, profile.requiredMethodNames) ||
      !_sameSet(apiAdapter.optionalMethodNames, profile.optionalMethodNames) ||
      !_sameSet(apiAdapter.capabilities, profile.capabilities) ||
      !_sameSet(apiAdapter.hostOperations, profile.hostOperations)) {
    return null;
  }

  final methods = apiAdapter.methodNames;
  final expectedMethods = profile.methodNames;
  if (methods.length != expectedMethods.length) return null;
  for (var index = 0; index < methods.length; index++) {
    if (methods[index] != expectedMethods[index]) return null;
  }
  return profile;
}

bool _sameSet<T>(Set<T> actual, Set<T> expected) =>
    actual.length == expected.length && actual.containsAll(expected);

final class _DartSourceSafetyPreflight {
  const _DartSourceSafetyPreflight({
    required this.allowedImports,
    required this.requiredDirectImports,
  });

  final Set<String> allowedImports;
  final Set<String> requiredDirectImports;

  _DartSourceSafetyResult inspect(String source, {required String relativePath}) {
    final parsed = parseString(
      content: source,
      throwIfDiagnostics: false,
      featureSet: FeatureSet.latestLanguageVersion(),
    );
    if (parsed.errors.any(
      (error) => error.diagnosticCode.severity == analyzer_error.DiagnosticSeverity.ERROR,
    )) {
      return _DartSourceSafetyResult(
        diagnostics: [
          for (final error in parsed.errors.where(
            (error) => error.diagnosticCode.severity == analyzer_error.DiagnosticSeverity.ERROR,
          ))
            PackageDiagnostic.error(
              code: 'plugin.source.invalid_dart',
              message: 'Entry must be valid Dart source.',
              relativePath: relativePath,
              sourceSpan: PluginSourceSpan(offset: error.offset, length: error.length),
            ),
        ],
        unit: null,
      );
    }
    final unit = parsed.unit;
    final diagnostics = <PackageDiagnostic>[];
    final directImportCounts = <String, int>{};
    for (final directive in unit.directives) {
      if (directive is! ImportDirective ||
          directive.deferredKeyword != null ||
          directive.configurations.isNotEmpty) {
        diagnostics.add(
          _error(
            'plugin.source.directive_forbidden',
            'Only direct imports from the selected profile are permitted.',
            relativePath,
            node: directive,
          ),
        );
        continue;
      }
      final uri = directive.uri.stringValue;
      if (uri == null || !allowedImports.contains(uri)) {
        diagnostics.add(
          _error(
            'plugin.source.import_forbidden',
            'The imported library is not available in the selected profile.',
            relativePath,
            node: directive,
          ),
        );
        continue;
      }
      final isRequiredDirectImport = requiredDirectImports.contains(uri);
      if (isRequiredDirectImport &&
          (directive.prefix != null || directive.combinators.isNotEmpty)) {
        diagnostics.add(
          _error(
            'plugin.source.required_import_invalid',
            'A required profile import must be direct and unfiltered.',
            relativePath,
            node: directive,
          ),
        );
        continue;
      }
      if (isRequiredDirectImport) {
        directImportCounts[uri] = (directImportCounts[uri] ?? 0) + 1;
      }
    }
    for (final uri in requiredDirectImports) {
      if (directImportCounts[uri] != 1) {
        diagnostics.add(
          _error(
            'plugin.source.required_import_invalid',
            'Each required profile import must appear exactly once.',
            relativePath,
          ),
        );
      }
    }
    if (unit.declarations.whereType<TopLevelVariableDeclaration>().isNotEmpty) {
      diagnostics.add(
        _error(
          'plugin.source.top_level_state_forbidden',
          'Top-level state is forbidden before runtime analysis.',
          relativePath,
          node: unit.declarations.whereType<TopLevelVariableDeclaration>().first,
        ),
      );
    }
    if (_hasUnambiguousBindings(unit, diagnostics, relativePath)) {
      unit.accept(_DeclarationInitializationSafety(diagnostics, relativePath, unit));
    }
    return _DartSourceSafetyResult(
      diagnostics: diagnostics,
      unit: unit,
    );
  }

  bool _hasUnambiguousBindings(
    CompilationUnit unit,
    List<PackageDiagnostic> diagnostics,
    String path,
  ) {
    // A getter and setter share one property; other author declarations and
    // import prefixes must not compete for the same top-level binding.
    const ordinary = 1;
    const getter = 2;
    const setter = 4;
    final bindings = <String, int>{
      for (final directive in unit.directives.whereType<ImportDirective>())
        if (directive.prefix case final prefix?) prefix.name: ordinary,
    };
    var unambiguous = true;
    void declare(String name, AstNode node, int kind) {
      final previous = bindings[name];
      final accessorPair =
          previous != null && (previous | kind) == (getter | setter) && (previous & kind) == 0;
      if (previous != null && !accessorPair) {
        unambiguous = false;
        diagnostics.add(
          _error(
            'plugin.source.declaration_name_conflict',
            'Author declarations must have unambiguous top-level names.',
            path,
            node: node,
          ),
        );
      }
      bindings[name] = (previous ?? 0) | kind;
    }

    for (final declaration in unit.declarations) {
      if (declaration is TopLevelVariableDeclaration) {
        for (final variable in declaration.variables.variables) {
          if (variable.name.lexeme != '_') declare(variable.name.lexeme, variable, ordinary);
        }
        continue;
      }
      final name = switch (declaration) {
        ClassDeclaration() => declaration.namePart.typeName.lexeme,
        MixinDeclaration() => declaration.name.lexeme,
        EnumDeclaration() => declaration.namePart.typeName.lexeme,
        ExtensionDeclaration() => declaration.name?.lexeme,
        ExtensionTypeDeclaration() => declaration.namePart.typeName.lexeme,
        TypeAlias() => declaration.name.lexeme,
        FunctionDeclaration() => declaration.name.lexeme,
        _ => null,
      };
      if (name == null) continue;
      final kind = declaration is FunctionDeclaration
          ? declaration.isGetter
                ? getter
                : declaration.isSetter
                ? setter
                : ordinary
          : ordinary;
      declare(name, declaration, kind);
    }
    return unambiguous;
  }
}

// D4rt loads static fields and enum values during analysis. Inert literal
// syntax is insufficient: its explicit and inferred types are also resolved
// through the enum's live member environment, which can invoke author getters.
final class _DeclarationInitializationSafety extends RecursiveAstVisitor<void> {
  _DeclarationInitializationSafety(this.diagnostics, this.path, CompilationUnit unit)
    : _types = {
        for (final declaration in unit.declarations)
          if (declaration is ClassDeclaration)
            declaration.namePart.typeName.lexeme: declaration
          else if (declaration is MixinDeclaration)
            declaration.name.lexeme: declaration,
      };

  final List<PackageDiagnostic> diagnostics;
  final String path;
  final Map<String, CompilationUnitMember> _types;
  Set<String>? _enumValueNames;

  // Literal inference and constructor argument checks perform these lookups
  // even when the author omitted every explicit type argument.
  static const _implicitTypeNames = {
    'Null',
    'String',
    'int',
    'double',
    'bool',
    'num',
    'List',
    'Map',
    'Set',
  };

  Set<String> _memberNames(Iterable<ClassMember> members, {bool instanceOnly = false}) => {
    for (final member in members)
      if (member is MethodDeclaration && (!instanceOnly || !member.isStatic))
        member.name.lexeme
      else if (member is FieldDeclaration && (!instanceOnly || !member.isStatic))
        for (final variable in member.fields.variables) variable.name.lexeme
      else if (!instanceOnly && member is ConstructorDeclaration && member.name != null)
        member.name!.lexeme,
  };

  @override
  void visitNamedType(NamedType node) {
    // Native collection resolution also uses the unqualified name for nested
    // generic types, so an import prefix is not sufficient for those nodes.
    if ((node.importPrefix == null || node.typeArguments != null) &&
        (_enumValueNames?.contains(node.name.lexeme) ?? false)) {
      _reject(node);
    }
    super.visitNamedType(node);
  }

  void _reject(AstNode node) => diagnostics.add(
    _error(
      'plugin.source.declaration_initialization_forbidden',
      'Declaration initialization must not execute author code during inspection.',
      path,
      node: node,
    ),
  );

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    if (node.isStatic) {
      for (final variable in node.fields.variables) {
        final initializer = variable.initializer;
        if (initializer != null && !_inert(initializer)) _reject(initializer);
      }
    }
    super.visitFieldDeclaration(node);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    final names = {
      ..._memberNames(node.body.members),
      for (final constant in node.body.constants) constant.name.lexeme,
    };
    final visited = <String>{};
    void addMixin(NamedType type) {
      if (!visited.add(type.name.lexeme)) return;
      switch (_types[type.name.lexeme]) {
        case final MixinDeclaration mixin:
          names.addAll(_memberNames(mixin.body.members, instanceOnly: true));
        case final ClassDeclaration mixin:
          names.addAll(_memberNames(mixin.body.members, instanceOnly: true));
          if (mixin.extendsClause?.superclass case final superclass?) addMixin(superclass);
          mixin.withClause?.mixinTypes.forEach(addMixin);
        default:
          break;
      }
    }

    node.withClause?.mixinTypes.forEach(addMixin);
    final previousNames = _enumValueNames;
    _enumValueNames = names;
    try {
      if (names.any(_implicitTypeNames.contains) ||
          node.body.constants.any(
            (constant) =>
                constant.arguments?.argumentList.arguments.any(
                  (argument) => !_inert(argument.argumentExpression),
                ) ??
                false,
          ) ||
          node.body.members.any(
            (member) => switch (member) {
              ConstructorDeclaration() => !_inertEnumConstructor(member),
              FieldDeclaration() =>
                !member.isStatic &&
                    member.fields.variables.any(
                      (variable) => variable.initializer != null && !_inert(variable.initializer!),
                    ),
              _ => false,
            },
          )) {
        _reject(node);
      }
      super.visitEnumDeclaration(node);
    } finally {
      _enumValueNames = previousNames;
    }
  }

  bool _inertEnumConstructor(ConstructorDeclaration constructor) {
    if (constructor.factoryKeyword != null) return true;
    if (constructor.constKeyword == null ||
        constructor.body is! EmptyFunctionBody ||
        constructor.initializers.isNotEmpty) {
      return false;
    }
    return constructor.parameters.parameters.every((parameter) {
      final defaultValue = parameter.defaultClause?.value;
      return (defaultValue == null || _inert(defaultValue)) &&
          (parameter is FieldFormalParameter || parameter is RegularFormalParameter);
    });
  }

  bool _inert(Expression expression) => switch (expression) {
    IntegerLiteral() ||
    DoubleLiteral() ||
    BooleanLiteral() ||
    NullLiteral() ||
    SimpleStringLiteral() => true,
    ParenthesizedExpression() => _inert(expression.expression),
    PrefixExpression() =>
      (expression.operator.lexeme == '-' || expression.operator.lexeme == '+') &&
          (expression.operand is IntegerLiteral || expression.operand is DoubleLiteral),
    ListLiteral() => expression.elements.every(
      (element) => element is Expression && _inert(element),
    ),
    SetOrMapLiteral() => expression.elements.every(
      (element) => switch (element) {
        MapLiteralEntry() => _inert(element.key) && _inert(element.value),
        Expression() => _inert(element),
        _ => false,
      },
    ),
    _ => false,
  };
}

final class _DartSourceSafetyResult {
  const _DartSourceSafetyResult({
    required this.diagnostics,
    required this.unit,
  });

  final List<PackageDiagnostic> diagnostics;
  final CompilationUnit? unit;
}

PackageDiagnostic _error(String code, String message, String path, {AstNode? node}) {
  return PackageDiagnostic.error(
    code: code,
    message: message,
    relativePath: path,
    sourceSpan: node == null ? null : PluginSourceSpan(offset: node.offset, length: node.length),
  );
}
