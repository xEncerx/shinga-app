import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/application/library_bookmarks.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/browser/state/state.dart';

LibraryBookmark _bookmark(String id) => LibraryBookmark(
  id: id,
  builtinKey: null,
  nameOverride: id,
  argb: 0xff000000,
  iconKey: BookmarkIcon.book,
  order: 0,
  revision: 1,
);

final class _Bookmarks implements LibraryBookmarks {
  final updates = StreamController<List<LibraryBookmark>>.broadcast(sync: true);
  final attempts = <List<String>>[];
  @override
  Stream<List<LibraryBookmark>> watch() => updates.stream;
  @override
  Future<void> reorder(List<String> ids, {PluginCancellationToken? cancellation}) async {
    attempts.add(ids);
    if (attempts.length == 1) throw StateError('write failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'failed optimistic reorder rolls back and retry uses current dictionary membership',
    () async {
      final bookmarks = _Bookmarks();
      final owner = BookmarkManagerCubit(bookmarks);
      final a = _bookmark('a');
      final b = _bookmark('b');
      final c = _bookmark('c');
      bookmarks.updates.add([a, b]);
      await owner.reorder([b, a]);
      expect(owner.state.items.map((item) => item.id), ['a', 'b']);
      expect(owner.state.mutation, isA<BookmarkMutation$ReorderFailure>());
      bookmarks.updates.add([a, c]);
      await owner.retryReorder();
      expect(bookmarks.attempts.last, ['a', 'c']);
      expect(owner.state.items.map((item) => item.id), ['a', 'c']);
      await owner.close();
      await bookmarks.updates.close();
    },
  );
}
