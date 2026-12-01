import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';

final class _Assets implements LibraryAssets {
  final pending = Completer<PreparedCover>();
  final discarded = <PreparedCover>[];
  @override
  Future<PreparedCover> prepareCover(String path, {PluginCancellationToken? cancellation}) =>
      pending.future;
  @override
  Future<void> discardCover(PreparedCover preparation) async => discarded.add(preparation);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _ReplacingAssets implements LibraryAssets {
  final discarded = <PreparedCover>[];
  final release = Completer<void>();
  @override
  Future<PreparedCover> prepareCover(String path, {PluginCancellationToken? cancellation}) async =>
      PreparedCover(path, Uint8List(0), 1, 1);
  @override
  Future<void> discardCover(PreparedCover preparation) async {
    discarded.add(preparation);
    if (preparation.id == 'first') await release.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('replacement stays pending until previous cleanup completes', () async {
    final assets = _ReplacingAssets();
    final owner = MetadataCoverCubit(assets);
    await owner.prepare('first');
    final replacement = owner.prepare('second');
    await Future<void>.delayed(Duration.zero);
    expect(owner.state, isA<MetadataCover$Pending>());
    assets.release.complete();
    await replacement;
    expect(owner.state, isA<MetadataCover$Ready>());
    await owner.prepare('third');
    expect(owner.state.prepared?.id, 'third');
    await owner.close();
  });

  test('a cover acquired after dialog closure is discarded exactly once', () async {
    final assets = _Assets();
    final owner = MetadataCoverCubit(assets);
    final work = owner.prepare('image');
    final closing = owner.close();
    final cover = PreparedCover('image', Uint8List(0), 1, 1);
    assets.pending.complete(cover);
    await work;
    await closing;
    expect(assets.discarded, [same(cover)]);
  });

  test('taking a prepared cover transfers cleanup to the recipient', () async {
    final assets = _Assets();
    final owner = MetadataCoverCubit(assets);
    final cover = PreparedCover('image', Uint8List(0), 1, 1);
    final work = owner.prepare('image');
    assets.pending.complete(cover);
    await work;
    expect(owner.take(), same(cover));
    await owner.close();
    expect(assets.discarded, isEmpty);
  });
}
