part of 'package:plugin_runtime/src/execution/plugin_executable_artifact.dart';

/// Runs the complete non-executing plugin package inspection pipeline.
final class PluginPackageInspector {
  /// Creates the sole artifact-producing inspection authority.
  const PluginPackageInspector({
    required this.manifestLoader,
    required this.catalog,
  });

  /// The bounded manifest loading stage.
  final PluginManifestLoader manifestLoader;

  /// The composition-linked API and runtime profile authority.
  final PluginProfileCatalog catalog;

  /// Inspects [package] without executing plugin code.
  Future<PluginPackageInspection> inspect(PluginPackageReader package) async {
    final loaded = await manifestLoader.load(package);
    final diagnostics = <PluginDiagnostic>[...loaded.diagnostics];
    if (loaded is! ManifestLoadSuccess) {
      return InvalidPluginPackage(diagnostics: diagnostics);
    }
    final manifest = loaded.manifest;

    final apiAdapter = catalog.apiRegistry.adapterForVersion(manifest.pluginApiVersion.value);
    if (apiAdapter == null) {
      diagnostics.add(
        PackageDiagnostic.error(
          code: 'plugin.compatibility.api_version_unsupported',
          message: 'The declared Plugin API version is unsupported.',
          manifestPath: const JsonPath.root().field('pluginApiVersion'),
        ),
      );
      return InvalidPluginPackage(diagnostics: diagnostics);
    }
    final adapter = catalog.runtimeAdapters.adapterForEntry(manifest.entry);
    if (adapter == null) {
      diagnostics.add(
        PackageDiagnostic.error(
          code: 'plugin.entry.adapter_unsupported',
          message: 'The entry extension is unsupported.',
          relativePath: manifest.entry.value,
          manifestPath: const JsonPath.root().field('entry'),
        ),
      );
      return InvalidPluginPackage(diagnostics: diagnostics);
    }
    final profile = catalog.resolve(manifest.pluginApiVersion.value, manifest.entry);
    if (profile == null) {
      diagnostics.add(
        PackageDiagnostic.error(
          code: 'plugin.api.bridge_unavailable',
          message: 'No exact runtime profile is available for this Plugin API.',
          relativePath: manifest.entry.value,
        ),
      );
      return InvalidPluginPackage(diagnostics: diagnostics);
    }

    final shapeDiagnostics = await _inspectPackageShape(package, manifest.entry.value);
    diagnostics.addAll(shapeDiagnostics);
    if (diagnostics.hasErrors) {
      return InvalidPluginPackage(diagnostics: diagnostics);
    }

    final built = await profile.runtimeBridge.inspect(package, manifest, profile.apiAdapter);
    diagnostics.addAll(built.diagnostics);
    final entryBytes = built.entryBytes;
    if (diagnostics.hasErrors || entryBytes == null) {
      return InvalidPluginPackage(diagnostics: diagnostics);
    }
    final artifact = _mintPluginExecutableArtifact(
      manifest: manifest,
      profile: profile,
      entryBytes: entryBytes,
    );
    return ValidPluginPackage._(
      manifest: manifest,
      artifact: artifact,
      diagnostics: diagnostics,
    );
  }

  Future<List<PackageDiagnostic>> _inspectPackageShape(
    PluginPackageReader package,
    String entryPath,
  ) async {
    final List<PluginPackageEntry> entries;
    try {
      entries = await package.listEntries(maxEntries: 3);
    } on PluginPackageReadException {
      return [
        PackageDiagnostic.error(
          code: 'plugin.package.entries_unreadable',
          message: 'Plugin package entries could not be read safely.',
          relativePath: '.',
        ),
      ];
    }
    final diagnostics = <PackageDiagnostic>[];
    for (final entry in entries) {
      if (entry.type != PluginPackageEntryType.file) {
        diagnostics.add(
          PackageDiagnostic.error(
            code: entry.type == PluginPackageEntryType.symbolicLink
                ? 'plugin.package.link_forbidden'
                : 'plugin.package.entry_kind_forbidden',
            message: 'Plugin packages may contain only regular files.',
            relativePath: isPortablePluginPackagePath(entry.relativePath)
                ? entry.relativePath
                : '.',
          ),
        );
      }
    }
    final files = entries.where((entry) => entry.type == PluginPackageEntryType.file).toList();
    final expected = {pluginManifestPath, entryPath};
    final actual = files.map((entry) => entry.relativePath).toSet();
    if (files.length != 2 || actual.length != 2 || !actual.containsAll(expected)) {
      diagnostics.add(
        PackageDiagnostic.error(
          code: 'plugin.package.shape_invalid',
          message: 'Plugin API v1 packages require exactly manifest.json and the declared entry.',
          relativePath: '.',
        ),
      );
    }
    return diagnostics;
  }
}
