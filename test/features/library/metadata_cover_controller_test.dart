import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';

final class _Images implements LibraryAssets {
  final pending = Completer<PreparedCover>();
  final first = PreparedCover(image.WebPEncoder().encode(image.Image(width: 2, height: 2)));
  @override
  Future<PreparedCover> prepareCover(String path) =>
      path == 'first' ? Future.value(first) : pending.future;
}

void main() {
  test('replacement retains the previous selection until ready, and take clears it', () async {
    final images = _Images();
    final owner = MetadataCoverCubit(images);
    addTearDown(owner.close);
    await owner.prepare('first');
    final work = owner.prepare('next');
    expect(owner.state.prepared, same(images.first));
    expect(owner.state, isA<MetadataCover$Pending>());
    final next = PreparedCover(image.WebPEncoder().encode(image.Image(width: 3, height: 2)));
    images.pending.complete(next);
    await work;
    expect(owner.take(), same(next));
    expect(owner.state.prepared, isNull);
  });
  for (final close in [true, false]) {
    test('late picker result cannot revive dismissed selection, close=$close', () async {
      final images = _Images();
      final owner = MetadataCoverCubit(images);
      final work = owner.prepare('next');
      final release = close ? owner.close() : owner.clear();
      images.pending.complete(images.first);
      await work;
      await release;
      expect(owner.state.prepared, isNull);
      if (!close) await owner.close();
    });
  }
  test('invalid replacement preserves the previous preview', () async {
    final images = _Images();
    final owner = MetadataCoverCubit(images);
    addTearDown(owner.close);
    await owner.prepare('first');
    final work = owner.prepare('next');
    images.pending.completeError(const FormatException());
    await work;
    expect(owner.state.prepared, same(images.first));
    expect(owner.state, isA<MetadataCover$Failure>());
  });
}
