import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/error/error.dart' as analyzer_error;
import 'package:d4rt/d4rt.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_plugin_api_v1_profile.dart';

/// Inspects Dart source through generic safety and one exact D4rt API profile.
final class D4rtPluginConformanceInspector {
  /// Creates the stateless D4rt conformance inspector.
  const D4rtPluginConformanceInspector();

  /// Inspects [source] without invoking provider methods.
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

    final IntrospectionResult introspection;
    try {
      introspection = D4rt().analyze(source: source, sources: sdkSources);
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
    return profile.inspect(
      introspection,
      authorUnit: safety.unit!,
      relativePath: relativePath,
    );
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
      apiAdapter.wireProtocolVersion != profile.wireProtocolVersion ||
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
          _error('plugin.source.invalid_dart', 'Entry must be valid Dart source.', relativePath),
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
        ),
      );
    }
    return _DartSourceSafetyResult(
      diagnostics: diagnostics,
      unit: unit,
    );
  }
}

final class _DartSourceSafetyResult {
  const _DartSourceSafetyResult({
    required this.diagnostics,
    required this.unit,
  });

  final List<PackageDiagnostic> diagnostics;
  final CompilationUnit? unit;
}

PackageDiagnostic _error(String code, String message, String path) {
  return PackageDiagnostic.error(code: code, message: message, relativePath: path);
}
