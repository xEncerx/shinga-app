import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' as analyzer_error;
import 'package:plugin_runtime/plugin_runtime.dart';

/// Reusable structural validator for one exact author entry.
final class D4rtPluginConformanceValidator {
  /// Creates a stateless Plugin API-v1 structural validator.
  const D4rtPluginConformanceValidator();

  /// The only package URI author source may import.
  static const String trustedSdkUri = 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

  /// Dart libraries available to author source.
  static const Set<String> allowedDartLibraries = {
    'dart:async',
    'dart:collection',
    'dart:convert',
    'dart:math',
  };

  /// Validates one author entry without executing it.
  List<PackageDiagnostic> validate(String source, {required String relativePath}) {
    final parsed = parseString(
      content: source,
      throwIfDiagnostics: false,
      featureSet: FeatureSet.latestLanguageVersion(),
    );
    if (parsed.errors.any(
      (error) => error.diagnosticCode.severity == analyzer_error.DiagnosticSeverity.ERROR,
    )) {
      return [
        _error('plugin.source.invalid_dart', 'Entry must be valid Dart source.', relativePath),
      ];
    }
    final unit = parsed.unit;
    final diagnostics = <PackageDiagnostic>[];
    _validateDirectives(unit, relativePath, diagnostics);
    _validateDeclarations(unit, relativePath, diagnostics);
    return diagnostics;
  }

  void _validateDirectives(
    CompilationUnit unit,
    String path,
    List<PackageDiagnostic> diagnostics,
  ) {
    var sdkImports = 0;
    for (final directive in unit.directives) {
      if (directive is! ImportDirective ||
          directive.deferredKeyword != null ||
          directive.configurations.isNotEmpty) {
        diagnostics.add(
          _error(
            'plugin.api.import_forbidden',
            'Only direct imports from the approved allowlist are permitted.',
            path,
          ),
        );
        continue;
      }
      final uri = directive.uri.stringValue;
      if (uri == trustedSdkUri) {
        sdkImports += 1;
        if (directive.prefix != null || directive.combinators.isNotEmpty) {
          diagnostics.add(
            _error(
              'plugin.api.sdk_import_invalid',
              'The SDK import cannot use a prefix or combinators.',
              path,
            ),
          );
        }
      } else if (uri == null || !allowedDartLibraries.contains(uri)) {
        diagnostics.add(
          _error(
            'plugin.api.import_forbidden',
            'Only the exact SDK URI and approved dart: libraries are permitted.',
            path,
          ),
        );
      }
    }
    if (sdkImports != 1) {
      diagnostics.add(
        _error(
          'plugin.api.sdk_import_invalid',
          'Entry must import the exact SDK URI once.',
          path,
        ),
      );
    }
  }

  void _validateDeclarations(
    CompilationUnit unit,
    String path,
    List<PackageDiagnostic> diagnostics,
  ) {
    if (unit.declarations.whereType<TopLevelVariableDeclaration>().isNotEmpty) {
      diagnostics.add(
        _error(
          'plugin.api.syntax_unsupported',
          'Top-level variables are outside the supported interpreter subset.',
          path,
        ),
      );
    }
    final publicDeclarations = unit.declarations.where((declaration) {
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
        .where((declaration) => declaration.namePart.typeName.lexeme == 'SourceProvider')
        .toList();
    if (publicDeclarations.length != 1 || providers.length != 1) {
      diagnostics.add(
        _error(
          'plugin.api.provider_count_invalid',
          'Entry must declare exactly one public class named SourceProvider.',
          path,
        ),
      );
      return;
    }
    _validateProvider(providers.single, path, diagnostics);
  }

  void _validateProvider(
    ClassDeclaration provider,
    String path,
    List<PackageDiagnostic> diagnostics,
  ) {
    final superclass = provider.extendsClause?.superclass;
    if (provider.finalKeyword == null ||
        provider.abstractKeyword != null ||
        superclass == null ||
        superclass.name.lexeme != 'SourceProviderBase' ||
        superclass.importPrefix != null ||
        superclass.typeArguments != null ||
        provider.withClause != null ||
        provider.implementsClause != null) {
      diagnostics.add(
        _error(
          'plugin.api.provider_declaration_invalid',
          'SourceProvider must be a concrete final direct SourceProviderBase subclass.',
          path,
        ),
      );
    }
    final constructors = provider.body.members.whereType<ConstructorDeclaration>().toList();
    if (constructors.length > 1 ||
        constructors.any(
          (constructor) =>
              constructor.name != null ||
              constructor.factoryKeyword != null ||
              constructor.parameters.parameters.isNotEmpty,
        )) {
      diagnostics.add(
        _error(
          'plugin.api.constructor_invalid',
          'SourceProvider requires an implicit or public zero-argument constructor.',
          path,
        ),
      );
    }

    const signatures = <String, ({String result, String? parameter, bool required})>{
      'getSearchSchema': (result: 'SourceSearchSchema', parameter: null, required: true),
      'search': (result: 'SourceSearchResult', parameter: 'SourceSearchRequest', required: true),
      'getTitle': (result: 'SourceTitleDetails', parameter: 'SourceTitleId', required: true),
      'getHome': (result: 'SourceHome', parameter: null, required: false),
      'getInitialReadUrl': (result: 'Uri', parameter: 'SourceTitleId', required: false),
    };
    final methods = <String, MethodDeclaration>{};
    for (final member in provider.body.members) {
      if (member is ConstructorDeclaration) continue;
      if (member is! MethodDeclaration) {
        if (!_isPrivateMember(member)) {
          diagnostics.add(
            _error(
              'plugin.api.provider_member_forbidden',
              'SourceProvider public members must match the exact API-v1 profile.',
              path,
            ),
          );
        }
        continue;
      }
      final name = member.name.lexeme;
      if (name.startsWith('_')) continue;
      if (name == 'context' || name.startsWith(r'$')) {
        diagnostics.add(
          _error(
            'plugin.api.reserved_member_override',
            'Runtime-owned context and reserved members cannot be overridden.',
            path,
          ),
        );
        continue;
      }
      final signature = signatures[name];
      if (signature == null || methods.containsKey(name)) {
        diagnostics.add(
          _error(
            'plugin.api.method_forbidden',
            'SourceProvider declares a public method outside exact API v1.',
            path,
          ),
        );
        continue;
      }
      methods[name] = member;
      if (!_matchesMethod(member, signature.result, signature.parameter)) {
        diagnostics.add(
          _error(
            'plugin.api.method_signature_invalid',
            'Provider method $name does not match its exact async signature.',
            path,
          ),
        );
      }
    }
    for (final entry in signatures.entries) {
      if (entry.value.required && !methods.containsKey(entry.key)) {
        diagnostics.add(
          _error(
            'plugin.api.method_missing',
            'Required provider method ${entry.key} is missing.',
            path,
          ),
        );
      }
    }
  }

  bool _matchesMethod(MethodDeclaration method, String result, String? parameter) {
    final returnType = method.returnType;
    if (method.isStatic ||
        method.isGetter ||
        method.isSetter ||
        returnType is! NamedType ||
        returnType.name.lexeme != 'Future' ||
        returnType.importPrefix != null ||
        returnType.typeArguments?.arguments.length != 1 ||
        !_isSimpleNamedType(returnType.typeArguments!.arguments.single, result) ||
        method.body.keyword?.lexeme != 'async' ||
        method.body.star != null) {
      return false;
    }
    final parameters = method.parameters?.parameters ?? const <FormalParameter>[];
    if (parameter == null) return parameters.isEmpty;
    if (parameters.length != 1) return false;
    final simple = parameters.single;
    return simple.isRequiredPositional &&
        simple.name != null &&
        simple.constFinalOrVarKeyword == null &&
        simple.covariantKeyword == null &&
        simple.defaultClause == null &&
        simple.functionTypedSuffix == null &&
        _isSimpleNamedType(simple.type, parameter);
  }

  bool _isSimpleNamedType(TypeAnnotation? type, String expected) {
    return type is NamedType &&
        type.name.lexeme == expected &&
        type.importPrefix == null &&
        type.typeArguments == null &&
        type.question == null;
  }

  bool _isPrivateMember(ClassMember member) {
    return switch (member) {
      FieldDeclaration() => member.fields.variables.every(
        (variable) => variable.name.lexeme.startsWith('_'),
      ),
      _ => false,
    };
  }

  PackageDiagnostic _error(String code, String message, String path) {
    return PackageDiagnostic.error(code: code, message: message, relativePath: path);
  }
}
