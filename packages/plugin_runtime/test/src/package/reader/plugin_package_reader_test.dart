import 'dart:async';
import 'dart:io';

import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:test/test.dart';

void main() {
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
