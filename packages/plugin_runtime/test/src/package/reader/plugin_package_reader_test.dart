import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:plugin_runtime/plugin_runtime_testing.dart';
import 'package:test/test.dart';

void main() {
  const loader = PluginManifestLoader(parser: PluginManifestParser());

  test('loader uses only the authoritative bounded read and owns its outcome', () async {
    final requests = <(String, int)>[];
    final result = await loader.load(
      _ReadOnlyPackage((path, maxBytes) async {
        requests.add((path, maxBytes));
        return utf8.encode(_manifest);
      }),
    );
    expect(requests, [('manifest.json', 262144)]);
    expect(result, isA<ManifestLoadSuccess>());
    final loaded = result as ManifestLoadSuccess;
    expect(loaded.manifest.id.value, 'dev.shinga.minimal');
    expect(loaded.manifest.entry.value, 'index.dart');
    expect(loaded.diagnostics, isEmpty);
    expect(loaded.diagnostics.clear, throwsUnsupportedError);
    expect(() => ManifestLoadFailure([]), throwsArgumentError);
    expect(
      () => ManifestLoadSuccess(loaded.manifest, [
        PackageDiagnostic.error(code: 'test.error', message: 'Failure.', relativePath: '.'),
      ]),
      throwsArgumentError,
    );
    final diagnostics = <PluginDiagnostic>[
      PackageDiagnostic.error(code: 'test.error', message: 'Failure.', relativePath: '.'),
    ];
    final failed = ManifestLoadFailure(diagnostics);
    diagnostics.clear();
    expect(failed.diagnostics.single.code, 'test.error');
    expect(failed.diagnostics.clear, throwsUnsupportedError);
  });

  test('loader maps every reader failure without exposing paths or causes', () async {
    const codes = {
      PluginPackageReadFailure.notFound: 'plugin.package.manifest_missing',
      PluginPackageReadFailure.notFile: 'plugin.package.manifest_not_file',
      PluginPackageReadFailure.tooLarge: 'plugin.package.manifest_too_large',
      PluginPackageReadFailure.symbolicLink: 'plugin.package.manifest_symbolic_link_forbidden',
      PluginPackageReadFailure.invalidPath: 'plugin.package.manifest_unreadable',
      PluginPackageReadFailure.outsidePackage: 'plugin.package.manifest_unreadable',
      PluginPackageReadFailure.changedDuringRead: 'plugin.package.manifest_unreadable',
      PluginPackageReadFailure.pathCaseMismatch: 'plugin.package.manifest_unreadable',
      PluginPackageReadFailure.io: 'plugin.package.manifest_unreadable',
    };
    for (final failure in PluginPackageReadFailure.values) {
      final result = await loader.load(
        _ReadOnlyPackage((_, _) async {
          throw PluginPackageReadException(
            failure: failure,
            relativePath: '/private/package-secret',
            cause: const FileSystemException('private contents', '/private/package-secret'),
          );
        }),
      );
      expect(result, isA<ManifestLoadFailure>(), reason: failure.name);
      final diagnostic = result.diagnostics.single as PackageDiagnostic;
      expect(diagnostic.code, codes[failure]);
      expect(diagnostic.relativePath, 'manifest.json');
      expect(diagnostic.message, isNot(contains('private')));
    }
  });

  test('loader strictly decodes UTF8 and consumes exactly one leading BOM', () async {
    for (final prefix in <List<int>>[
      [],
      [0xef, 0xbb, 0xbf],
    ]) {
      final result = await loader.load(
        MemoryPluginPackageReader(
          files: {
            'manifest.json': [...prefix, ...utf8.encode(_manifest)],
          },
        ),
      );
      expect(result, isA<ManifestLoadSuccess>());
    }
    for (final malformed in <List<int>>[
      [0xff],
      [0xc2],
      [0xc0, 0xaf],
      [0xed, 0xa0, 0x80],
      [...utf8.encode(_manifest), 0xe2, 0x82],
    ]) {
      final result = await loader.load(
        MemoryPluginPackageReader(
          files: {'manifest.json': malformed},
        ),
      );
      expect(result, isA<ManifestLoadFailure>());
      expect(result.diagnostics.single.code, 'plugin.package.manifest_invalid_utf8');
    }
    final doubled = await loader.load(
      MemoryPluginPackageReader(
        files: {
          'manifest.json': [0xef, 0xbb, 0xbf, 0xef, 0xbb, 0xbf, ...utf8.encode(_manifest)],
        },
      ),
    );
    expect(doubled, isA<ManifestLoadFailure>());
    expect(doubled.diagnostics.single.code, 'manifest.json.invalid');
  });

  test('memory reads isolate caller and returned aliases without rewriting bytes', () async {
    final original = <int>[0xef, 0xbb, 0xbf, ...utf8.encode(' $_manifest\n')];
    final expected = List<int>.of(original);
    final files = <String, List<int>>{'manifest.json': original};
    final reader = MemoryPluginPackageReader(files: files);
    original.fillRange(0, original.length, 0);
    files.clear();
    final first = await reader.readBytes('manifest.json', maxBytes: expected.length);
    expect(first, expected);
    first.fillRange(0, first.length, 0);
    expect(await reader.readBytes('manifest.json', maxBytes: expected.length), expected);
    expect(await loader.load(reader), isA<ManifestLoadSuccess>());
  });

  test('real filesystem loader accepts exact size and rejects one-over before decode', () async {
    final root = await Directory.systemTemp.createTemp('plugin-loader-size-');
    addTearDown(() => root.delete(recursive: true));
    final manifest = File('${root.path}/manifest.json');
    final reader = DirectoryPluginPackageReader(root);
    final bytes = <int>[
      ...utf8.encode(_manifest),
      ...List.filled(262144 - utf8.encode(_manifest).length, 0x20),
    ];
    await manifest.writeAsBytes(bytes);
    expect(await loader.load(reader), isA<ManifestLoadSuccess>());
    expect(await reader.readBytes('manifest.json', maxBytes: 262144), bytes);
    await manifest.writeAsBytes([...bytes, 0xff]);
    var beganRead = false;
    final oversized = await runZoned(
      () => loader.load(reader),
      zoneValues: {
        #pluginRuntimeBeforeStableRead: (File _) {
          beganRead = true;
        },
      },
    );
    expect(oversized, isA<ManifestLoadFailure>());
    expect(oversized.diagnostics.single.code, 'plugin.package.manifest_too_large');
    expect(beganRead, isFalse);
  });

  test('real filesystem failures and a disappeared stable file are normalized', () async {
    final root = await Directory.systemTemp.createTemp('plugin-loader-failure-');
    addTearDown(() => root.delete(recursive: true));
    final missingRoot = Directory('${root.path}/missing');
    final missing = await loader.load(DirectoryPluginPackageReader(missingRoot));
    expect(missing, isA<ManifestLoadFailure>());
    expect(missing.diagnostics.single.code, 'plugin.package.manifest_unreadable');
    final reader = DirectoryPluginPackageReader(root);
    expect((await loader.load(reader)).diagnostics.single.code, 'plugin.package.manifest_missing');
    final directory = await Directory('${root.path}/manifest.json').create();
    expect((await loader.load(reader)).diagnostics.single.code, 'plugin.package.manifest_not_file');
    await directory.delete();
    await File('${root.path}/manifest.json').writeAsString(_manifest);
    final disappeared = await runZoned(
      () => loader.load(reader),
      zoneValues: {
        #pluginRuntimeBeforeStableRead: (File file) async {
          await file.delete();
        },
      },
    );
    expect(disappeared, isA<ManifestLoadFailure>());
    final diagnostic = disappeared.diagnostics.single as PackageDiagnostic;
    expect(diagnostic.code, 'plugin.package.manifest_unreadable');
    expect(diagnostic.relativePath, 'manifest.json');
    expect(diagnostic.message, isNot(contains(root.path)));
  });

  test('real filesystem reads reject terminal and parent links', () async {
    final root = await Directory.systemTemp.createTemp('plugin-reader-links-');
    addTearDown(() => root.delete(recursive: true));
    final real = await Directory('${root.path}/real').create();
    await File('${real.path}/manifest.json').writeAsString(_manifest);
    await Link('${root.path}/manifest.json').create('${real.path}/manifest.json');
    final reader = DirectoryPluginPackageReader(root);
    expect(
      (await loader.load(reader)).diagnostics.single.code,
      'plugin.package.manifest_symbolic_link_forbidden',
    );
    await Link('${root.path}/alias').create(real.path);
    await expectLater(
      reader.readBytes('alias/manifest.json', maxBytes: 262144),
      throwsA(
        isA<PluginPackageReadException>().having(
          (error) => error.failure,
          'failure',
          PluginPackageReadFailure.symbolicLink,
        ),
      ),
    );
  }, skip: Platform.isWindows ? 'Requires unprivileged filesystem link creation.' : false);

  test('directory listing ignores structural directories and stops at one-over', () async {
    final root = await Directory.systemTemp.createTemp('plugin-reader-list-');
    addTearDown(() => root.delete(recursive: true));
    await Directory('${root.path}/a/b/c').create(recursive: true);
    await File('${root.path}/one').writeAsString('1');
    await File('${root.path}/two').writeAsString('2');

    final reader = DirectoryPluginPackageReader(root);
    expect(await reader.listEntries(maxEntries: 2), hasLength(2));
    await File('${root.path}/three').writeAsString('3');
    await expectLater(
      reader.listEntries(maxEntries: 2),
      throwsA(
        isA<PluginPackageReadException>().having(
          (error) => error.failure,
          'failure',
          PluginPackageReadFailure.tooLarge,
        ),
      ),
    );
  });

  test('stable read rejects exact-case mismatch and mutation during read', () async {
    final root = await Directory.systemTemp.createTemp('plugin-reader-stable-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/Index.dart');
    await file.writeAsString('before');
    final reader = DirectoryPluginPackageReader(root);

    await expectLater(
      reader.readBytes('index.dart', maxBytes: 1024),
      throwsA(
        isA<PluginPackageReadException>().having(
          (error) => error.failure,
          'failure',
          PluginPackageReadFailure.pathCaseMismatch,
        ),
      ),
    );
    await expectLater(
      runZoned(
        () => reader.readBytes('Index.dart', maxBytes: 1024),
        zoneValues: {
          #pluginRuntimeBeforeStableRead: (File target) async {
            await target.writeAsString('after');
          },
        },
      ),
      throwsA(
        isA<PluginPackageReadException>().having(
          (error) => error.failure,
          'failure',
          PluginPackageReadFailure.changedDuringRead,
        ),
      ),
    );
  });

  test('bounded stable read accepts exact bytes and rejects one-over early', () async {
    final root = await Directory.systemTemp.createTemp('plugin-reader-limit-');
    addTearDown(() => root.delete(recursive: true));
    await File('${root.path}/entry.dart').writeAsBytes(List.filled(262145, 97));
    final reader = DirectoryPluginPackageReader(root);

    await expectLater(
      reader.readBytes('entry.dart', maxBytes: 262144),
      throwsA(
        isA<PluginPackageReadException>().having(
          (error) => error.failure,
          'failure',
          PluginPackageReadFailure.tooLarge,
        ),
      ),
    );
    await File('${root.path}/entry.dart').writeAsBytes(List.filled(262144, 97));
    expect(await reader.readBytes('entry.dart', maxBytes: 262144), hasLength(262144));
  });
}

const _manifest =
    '{"manifestVersion":1,"id":"dev.shinga.minimal","name":"Minimal Source","version":"1.0.0","pluginApiVersion":1,"entry":"index.dart"}';

// Only the existing reader boundary is substituted: listing must not be part of
// manifest loading, and the requested byte limit is observable to this reader.
final class _ReadOnlyPackage implements PluginPackageReader {
  _ReadOnlyPackage(this.read);

  final Future<List<int>> Function(String, int) read;

  @override
  Future<List<int>> readBytes(String relativePath, {required int maxBytes}) =>
      read(relativePath, maxBytes);

  @override
  Future<List<PluginPackageEntry>> listEntries({required int maxEntries}) =>
      throw StateError('Manifest loading must not list or preflight package files.');
}
