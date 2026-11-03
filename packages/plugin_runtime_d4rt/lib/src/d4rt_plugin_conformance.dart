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
    final unit = inspectSource(source: source);
    if (unit.hasErrors) {
      return _DartSourceSafetyResult(
        diagnostics: [
          for (final error in unit.diagnostics.where(
            (error) => error.severity == SourceDiagnosticSeverity.error,
          ))
            PackageDiagnostic.error(
              code: 'plugin.source.invalid_dart',
              message: 'Entry must be valid Dart source.',
              relativePath: relativePath,
              sourceSpan: PluginSourceSpan(offset: error.span.offset, length: error.span.length),
            ),
        ],
        unit: null,
      );
    }
    // Syntax inspection intentionally does not load imports.
    final diagnostics = <PackageDiagnostic>[];
    final directImportCounts = <String, int>{};
    for (final directive in unit.directives) {
      if (directive.kind != SourceDirectiveKind.import ||
          directive.isDeferred ||
          directive.isConditional) {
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
      final uri = directive.uri;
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
      if (isRequiredDirectImport && (directive.prefix != null || directive.hasCombinators)) {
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
    if (unit.declarations.whereType<SourceVariables>().isNotEmpty) {
      diagnostics.add(
        _error(
          'plugin.source.top_level_state_forbidden',
          'Top-level state is forbidden before runtime analysis.',
          relativePath,
          node: unit.declarations.whereType<SourceVariables>().first,
        ),
      );
    }
    if (_hasUnambiguousBindings(unit, diagnostics, relativePath)) {
      _DeclarationInitializationSafety(diagnostics, relativePath, unit).inspect(unit);
    }
    return _DartSourceSafetyResult(
      diagnostics: diagnostics,
      unit: unit,
    );
  }

  bool _hasUnambiguousBindings(
    SourceInspection unit,
    List<PackageDiagnostic> diagnostics,
    String path,
  ) {
    // A getter and setter share one property; other author declarations and
    // import prefixes must not compete for the same top-level binding.
    const ordinary = 1;
    const getter = 2;
    const setter = 4;
    final bindings = <String, int>{
      for (final directive in unit.directives)
        if (directive.kind == SourceDirectiveKind.import && directive.prefix != null)
          directive.prefix!: ordinary,
    };
    var unambiguous = true;
    void declare(String name, SourceNode node, int kind) {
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
      if (declaration is SourceVariables) {
        for (final variable in declaration.variables) {
          if (variable.name != '_') declare(variable.name, variable, ordinary);
        }
        continue;
      }
      final name = declaration.name;
      if (name == null) continue;
      final kind = declaration is SourceCallable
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

// Keep initialization admission syntactic even though source inspection and
// metadata analysis do not execute initializers. The accepted subset must also
// remain safe when declarations are subsequently realized by the runtime.
final class _DeclarationInitializationSafety {
  _DeclarationInitializationSafety(this.diagnostics, this.path, SourceInspection unit)
    : _types = {
        for (final declaration in unit.declarations.whereType<SourceTypeDeclaration>())
          if (declaration.kind == SourceDeclarationKind.classType ||
              declaration.kind == SourceDeclarationKind.mixin)
            declaration.name!: declaration,
      };

  final List<PackageDiagnostic> diagnostics;
  final String path;
  final Map<String, SourceTypeDeclaration> _types;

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

  void inspect(SourceInspection unit) {
    for (final declaration in unit.declarations.whereType<SourceTypeDeclaration>()) {
      final names = declaration.kind == SourceDeclarationKind.enumType
          ? _enumNames(declaration)
          : null;
      if (names != null && !_inertEnum(declaration, names)) _reject(declaration);
      for (final occurrence in declaration.syntax) {
        if (occurrence is SourceType) {
          // Nested native collection resolution also uses unqualified names.
          if ((occurrence.prefix == null || occurrence.hasTypeArguments) &&
              (names?.contains(occurrence.name) ?? false)) {
            _reject(occurrence);
          }
        } else if (occurrence is SourceVariables && occurrence.isStatic) {
          for (final variable in occurrence.variables) {
            final initializer = variable.initializer;
            if (initializer != null && !_inert(initializer)) _reject(initializer);
          }
        }
      }
    }
  }

  Set<String> _enumNames(SourceTypeDeclaration declaration) {
    final names = {
      ...declaration.memberNames(),
      for (final constant in declaration.constants) constant.name,
    };
    final visited = <String>{};
    void addMixin(SourceType type) {
      if (!visited.add(type.name!)) return;
      final mixin = _types[type.name];
      if (mixin == null) return;
      names.addAll(mixin.memberNames(instanceOnly: true));
      if (mixin.kind == SourceDeclarationKind.classType) {
        if (mixin.superclass case final superclass?) addMixin(superclass);
        mixin.mixins.forEach(addMixin);
      }
    }

    declaration.mixins.forEach(addMixin);
    return names;
  }

  bool _inertEnum(SourceTypeDeclaration declaration, Set<String> names) =>
      !names.any(_implicitTypeNames.contains) &&
      declaration.constants.every((constant) => constant.arguments.every(_inert)) &&
      declaration.members.every(
        (member) => switch (member) {
          SourceCallable(kind: SourceDeclarationKind.constructor) => _inertEnumConstructor(member),
          SourceVariables(isStatic: false) => member.variables.every(
            (variable) => variable.initializer == null || _inert(variable.initializer!),
          ),
          _ => true,
        },
      );

  bool _inertEnumConstructor(SourceCallable constructor) {
    if (constructor.isFactory) return true;
    if (!constructor.isConst ||
        constructor.bodyKind != SourceBodyKind.empty ||
        constructor.initializerCount != 0) {
      return false;
    }
    return constructor.parameters.every(
      (parameter) =>
          (parameter.defaultValue == null || _inert(parameter.defaultValue!)) &&
          (parameter.form == SourceParameterForm.field ||
              parameter.form == SourceParameterForm.regular),
    );
  }

  void _reject(SourceNode node) => diagnostics.add(
    _error(
      'plugin.source.declaration_initialization_forbidden',
      'Declaration initialization must not execute author code during inspection.',
      path,
      node: node,
    ),
  );

  bool _inert(SourceExpression expression) => switch (expression.kind) {
    SourceExpressionKind.number || SourceExpressionKind.literal => true,
    SourceExpressionKind.parenthesized => _inert(expression.children.single),
    SourceExpressionKind.prefix =>
      (expression.operator == '-' || expression.operator == '+') &&
          expression.children.single.kind == SourceExpressionKind.number,
    SourceExpressionKind.list => expression.children.every(_inert),
    SourceExpressionKind.setOrMap => expression.children.every(
      (element) => element.kind == SourceExpressionKind.mapEntry
          ? element.children.every(_inert)
          : _inert(element),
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
  final SourceInspection? unit;
}

PackageDiagnostic _error(String code, String message, String path, {SourceNode? node}) {
  return PackageDiagnostic.error(
    code: code,
    message: message,
    relativePath: path,
    sourceSpan: node == null
        ? null
        : PluginSourceSpan(offset: node.span.offset, length: node.span.length),
  );
}
