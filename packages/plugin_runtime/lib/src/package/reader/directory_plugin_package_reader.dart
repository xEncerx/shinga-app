import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_entry.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_read_exception.dart';
import 'package:plugin_runtime/src/package/reader/plugin_package_reader.dart';

typedef _BeforeStableRead = FutureOr<void> Function(File file);

const _beforeStableReadZoneKey = #pluginRuntimeBeforeStableRead;

/// Reads a plugin package stored in a filesystem directory.
///
/// Symbolic links and junctions in requested paths are rejected. Hard links
/// are treated as regular files and are bounded by the same stable-read checks.
final class DirectoryPluginPackageReader implements PluginPackageReader {
  /// Creates a reader rooted at [directory].
  DirectoryPluginPackageReader(Directory directory) : _directory = directory.absolute;

  final Directory _directory;

  @override
  Future<List<PluginPackageEntry>> listEntries({required int maxEntries}) async {
    if (maxEntries < 0) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'must not be negative');
    }
    final entries = <PluginPackageEntry>[];
    try {
      final root = await _directory.resolveSymbolicLinks();
      await for (final entity in Directory(root).list(recursive: true, followLinks: false)) {
        final relativePath = p.posix.joinAll(
          p.relative(entity.path, from: root).split(p.separator),
        );
        final type = FileSystemEntity.typeSync(entity.path, followLinks: false);
        final entryType = type.pluginPackageEntryType;
        if (entryType == PluginPackageEntryType.directory) continue;
        entries.add(
          PluginPackageEntry(
            relativePath: relativePath,
            type: entryType,
            size: entryType == PluginPackageEntryType.file
                ? FileStat.statSync(entity.path).size
                : 0,
          ),
        );
        if (entries.length > maxEntries) {
          throw PluginPackageReadException(
            failure: PluginPackageReadFailure.tooLarge,
            relativePath: '.',
            maxBytes: maxEntries,
          );
        }
      }
    } on PluginPackageReadException {
      rethrow;
    } on FileSystemException catch (error) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.io,
        relativePath: '.',
        cause: error,
      );
    }
    entries.sort((left, right) => left.relativePath.compareTo(right.relativePath));
    return List.unmodifiable(entries);
  }

  @override
  Future<PluginPackageEntry?> stat(String relativePath) async {
    final resolved = await _resolve(relativePath);
    try {
      await _rejectParentLinks(resolved, relativePath);
      final type = FileSystemEntity.typeSync(resolved, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        return null;
      }

      final entryType = type.pluginPackageEntryType;
      final size = entryType == PluginPackageEntryType.file
          ? await FileStat.stat(resolved).then((value) => value.size)
          : 0;
      return PluginPackageEntry(
        relativePath: relativePath,
        type: entryType,
        size: size,
      );
    } on PluginPackageReadException {
      rethrow;
    } on FileSystemException catch (error) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.io,
        relativePath: relativePath,
        cause: error,
      );
    }
  }

  @override
  Future<List<int>> readBytes(
    String relativePath, {
    required int maxBytes,
  }) async {
    if (maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'must not be negative');
    }

    final resolved = await _resolve(relativePath);
    final beforeRead = await _snapshotRegularFile(resolved, relativePath);
    if (beforeRead.size > maxBytes) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.tooLarge,
        relativePath: relativePath,
        maxBytes: maxBytes,
      );
    }
    final beforeStableRead = Zone.current[_beforeStableReadZoneKey];
    if (beforeStableRead is _BeforeStableRead) {
      await beforeStableRead(File(resolved));
    }
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in File(resolved).openRead(0, maxBytes + 1)) {
        bytes.add(chunk);
        if (bytes.length > maxBytes) {
          throw PluginPackageReadException(
            failure: PluginPackageReadFailure.tooLarge,
            relativePath: relativePath,
            maxBytes: maxBytes,
          );
        }
      }
      final afterRead = await _snapshotRegularFile(resolved, relativePath);
      if (afterRead != beforeRead || bytes.length != afterRead.size) {
        throw PluginPackageReadException(
          failure: PluginPackageReadFailure.changedDuringRead,
          relativePath: relativePath,
        );
      }
      return bytes.takeBytes();
    } on PluginPackageReadException {
      rethrow;
    } on FileSystemException catch (error) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.io,
        relativePath: relativePath,
        cause: error,
      );
    }
  }

  Future<({int size, DateTime modified, DateTime changed, int mode})> _snapshotRegularFile(
    String resolved,
    String relativePath,
  ) async {
    await _rejectParentLinks(resolved, relativePath);
    final type = FileSystemEntity.typeSync(resolved, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.symbolicLink,
        relativePath: relativePath,
      );
    }
    if (type == FileSystemEntityType.notFound) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.notFound,
        relativePath: relativePath,
      );
    }
    if (type != FileSystemEntityType.file) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.notFile,
        relativePath: relativePath,
      );
    }

    final canonicalPath = await File(resolved).resolveSymbolicLinks();
    if (!p.equals(resolved, canonicalPath)) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.symbolicLink,
        relativePath: relativePath,
      );
    }
    final stat = await FileStat.stat(resolved);
    return (
      size: stat.size,
      modified: stat.modified,
      changed: stat.changed,
      mode: stat.mode,
    );
  }

  Future<String> _resolve(String relativePath) async {
    if (!isPortablePluginPackagePath(relativePath)) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.invalidPath,
        relativePath: relativePath,
      );
    }

    try {
      final root = await _directory.resolveSymbolicLinks();
      final resolved = p.normalize(p.joinAll([root, ...relativePath.split('/')]));
      if (!p.equals(root, resolved) && !p.isWithin(root, resolved)) {
        throw PluginPackageReadException(
          failure: PluginPackageReadFailure.outsidePackage,
          relativePath: relativePath,
        );
      }
      await _verifyExactPathCase(root, relativePath);
      return resolved;
    } on PluginPackageReadException {
      rethrow;
    } on FileSystemException catch (error) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.io,
        relativePath: relativePath,
        cause: error,
      );
    }
  }

  Future<void> _verifyExactPathCase(String root, String relativePath) async {
    var current = root;
    final segments = relativePath.split('/');
    for (var index = 0; index < segments.length; index += 1) {
      final directory = Directory(current);
      if (!directory.existsSync()) return;
      final segment = segments[index];
      String? exactPath;
      var hasCaseFoldedMatch = false;
      await for (final entity in directory.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (name == segment) {
          exactPath = entity.path;
          break;
        }
        if (name.toLowerCase() == segment.toLowerCase()) {
          hasCaseFoldedMatch = true;
        }
      }
      if (exactPath == null) {
        final platformAliasExists =
            FileSystemEntity.typeSync(
              p.join(current, segment),
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound;
        if (hasCaseFoldedMatch || platformAliasExists) {
          throw PluginPackageReadException(
            failure: PluginPackageReadFailure.pathCaseMismatch,
            relativePath: relativePath,
          );
        }
        return;
      }
      if (index == segments.length - 1) return;
      if (FileSystemEntity.typeSync(exactPath, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      current = exactPath;
    }
  }

  Future<void> _rejectParentLinks(String resolved, String relativePath) async {
    var current = _directory.absolute.path;
    final segments = relativePath.split('/');
    for (final segment in segments.take(segments.length - 1)) {
      current = p.join(current, segment);
      final type = FileSystemEntity.typeSync(current, followLinks: false);
      if (type == FileSystemEntityType.link) {
        throw PluginPackageReadException(
          failure: PluginPackageReadFailure.symbolicLink,
          relativePath: relativePath,
        );
      }
      if (type == FileSystemEntityType.notFound) {
        return;
      }
    }

    final root = await _directory.resolveSymbolicLinks();
    final canonicalParent = await Directory(p.dirname(resolved)).resolveSymbolicLinks();
    if (!p.equals(root, canonicalParent) && !p.isWithin(root, canonicalParent)) {
      throw PluginPackageReadException(
        failure: PluginPackageReadFailure.outsidePackage,
        relativePath: relativePath,
      );
    }
  }
}

extension on FileSystemEntityType {
  PluginPackageEntryType get pluginPackageEntryType => switch (this) {
    FileSystemEntityType.file => PluginPackageEntryType.file,
    FileSystemEntityType.directory => PluginPackageEntryType.directory,
    FileSystemEntityType.link => PluginPackageEntryType.symbolicLink,
    _ => PluginPackageEntryType.other,
  };
}
