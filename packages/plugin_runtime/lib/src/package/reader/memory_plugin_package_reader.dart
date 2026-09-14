import 'dart:typed_data';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_entry.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_read_exception.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_reader.dart';

/// Reads an in-memory plugin package for deterministic tests.
final class MemoryPluginPackageReader implements PluginPackageReader {
  /// Creates a reader from defensive copies of [files] and [directories].
  MemoryPluginPackageReader({
    Map<String, List<int>> files = const {},
    Set<String> directories = const {},
  }) : _files = {
         for (final entry in files.entries)
           _validatedPath(entry.key): Uint8List.fromList(entry.value),
       },
       _directories = {for (final path in directories) _validatedPath(path)};

  final Map<String, Uint8List> _files;
  final Set<String> _directories;

  @override
  Future<List<PluginPackageEntry>> listEntries({required int maxEntries}) async {
    if (maxEntries < 0) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'must not be negative');
    }
    final entries = <PluginPackageEntry>[
      for (final entry in _files.entries)
        PluginPackageEntry(
          relativePath: entry.key,
          type: PluginPackageEntryType.file,
          size: entry.value.length,
        ),
    ]..sort((left, right) => left.relativePath.compareTo(right.relativePath));
    if (entries.length > maxEntries) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.tooLarge,
        relativePath: '.',
        maxBytes: maxEntries,
      );
    }
    return List.unmodifiable(entries);
  }

  @override
  Future<PluginPackageEntry?> stat(String relativePath) async {
    _validatePath(relativePath);
    final bytes = _files[relativePath];
    if (bytes != null) {
      return PluginPackageEntry(
        relativePath: relativePath,
        type: PluginPackageEntryType.file,
        size: bytes.length,
      );
    }
    if (_directories.contains(relativePath)) {
      return PluginPackageEntry(
        relativePath: relativePath,
        type: PluginPackageEntryType.directory,
        size: 0,
      );
    }
    return null;
  }

  @override
  Future<List<int>> readBytes(
    String relativePath, {
    required int maxBytes,
  }) async {
    if (maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must not be negative');
    }
    _validatePath(relativePath);
    final bytes = _files[relativePath];
    if (bytes == null) {
      throw PluginPackageReadException(
        failure: _directories.contains(relativePath)
            ? PluginPackageReadFailure.notFile
            : PluginPackageReadFailure.notFound,
        relativePath: relativePath,
      );
    }
    if (bytes.length > maxBytes) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.tooLarge,
        relativePath: relativePath,
        maxBytes: maxBytes,
      );
    }
    return Uint8List.fromList(bytes);
  }

  static String _validatedPath(String relativePath) {
    _validatePath(relativePath);
    return relativePath;
  }

  static void _validatePath(String relativePath) {
    if (!isPortablePluginPackagePath(relativePath)) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.invalidPath,
        relativePath: relativePath,
      );
    }
  }
}
