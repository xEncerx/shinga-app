import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/loading/manifest_load_result.dart';
import 'package:plugin_runtime/src/package/package_diagnostic.dart';
import 'package:plugin_runtime/src/package/reader/reader.dart';

/// Loads and parses the manifest stored in a plugin package.
final class PluginManifestLoader {
  /// Creates a loader using [parser] and a bounded manifest size.
  const PluginManifestLoader({
    required this.parser,
    this.maxManifestBytes = defaultMaxManifestBytes,
  }) : assert(maxManifestBytes >= 0, 'maxManifestBytes must not be negative.');

  /// The default maximum manifest size of 256 KiB.
  static const int defaultMaxManifestBytes = 256 * 1024;

  /// The parser used after strict UTF-8 decoding.
  final PluginManifestParser parser;

  /// The maximum accepted manifest size in bytes.
  final int maxManifestBytes;

  /// Loads, decodes, and parses `manifest.json` from [package].
  Future<ManifestLoadResult> load(PluginPackageReader package) async {
    final List<int> bytes;
    try {
      bytes = await package.readBytes(
        pluginManifestPath,
        maxBytes: maxManifestBytes,
      );
    } on PluginPackageReadException catch (error) {
      return ManifestLoadFailure([_readFailureDiagnostic(error)]);
    }
    return decode(bytes);
  }

  /// Strictly decodes manifest bytes without altering their signed framing.
  ///
  /// Package reads own the byte ceiling; signing shares this decoder. The UTF-8
  /// codec consumes exactly one leading BOM; a second remains invalid JSON.
  ManifestLoadResult decode(List<int> bytes) {
    final String source;
    try {
      source = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      return ManifestLoadFailure([
        _error(
          code: 'plugin.package.manifest_invalid_utf8',
          message: 'manifest.json must contain valid UTF-8 text.',
        ),
      ]);
    }

    final parsed = parser.parse(source);
    final manifest = parsed.manifest;
    return manifest == null || parsed.diagnostics.hasErrors
        ? ManifestLoadFailure(parsed.diagnostics)
        : ManifestLoadSuccess(manifest, parsed.diagnostics);
  }

  PackageDiagnostic _readFailureDiagnostic(PluginPackageReadException error) {
    return switch (error.failure) {
      PluginPackageReadFailure.notFound => _error(
        code: 'plugin.package.manifest_missing',
        message: 'Plugin package does not contain manifest.json.',
      ),
      PluginPackageReadFailure.tooLarge => _manifestTooLarge(),
      PluginPackageReadFailure.notFile => _error(
        code: 'plugin.package.manifest_not_file',
        message: 'manifest.json must be a regular file.',
      ),
      PluginPackageReadFailure.symbolicLink => _error(
        code: 'plugin.package.manifest_symbolic_link_forbidden',
        message: 'manifest.json must not be a symbolic link.',
      ),
      PluginPackageReadFailure.invalidPath ||
      PluginPackageReadFailure.outsidePackage ||
      PluginPackageReadFailure.changedDuringRead ||
      PluginPackageReadFailure.pathCaseMismatch ||
      PluginPackageReadFailure.io => _error(
        code: 'plugin.package.manifest_unreadable',
        message: 'manifest.json could not be read.',
      ),
    };
  }

  PackageDiagnostic _manifestTooLarge() {
    return _error(
      code: 'plugin.package.manifest_too_large',
      message: 'manifest.json must not exceed $maxManifestBytes bytes.',
    );
  }

  PackageDiagnostic _error({required DiagnosticCode code, required String message}) {
    return PackageDiagnostic.error(
      code: code,
      message: message,
      relativePath: pluginManifestPath,
    );
  }
}
