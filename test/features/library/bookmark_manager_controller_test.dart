import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/browser/state/state.dart';

void main() {
  test('optimistic retry preserves surviving order and adopts live labels and additions', () async {
    LibraryBookmark item(int suffix, String name) => LibraryBookmark(
      id: '00000000-0000-4000-8000-00000000000$suffix',
      nameOverride: name,
      builtinKey: null,
      iconKey: BookmarkIcon.book,
      argb: 1,
    );
    final first = item(5, 'First');
    final removed = item(6, 'Gone');
    final last = item(7, 'Last');
    final renamed = item(7, 'Renamed');
    final added = item(8, 'New');
    final directory = StreamController<BookmarkDirectory>(sync: true);
    addTearDown(directory.close);
    final attempts = <List<String>>[];
    final firstRequest = Completer<void>();
    final secondRequest = Completer<void>();
    final manager = BookmarkManagerCubit.using(
      directory: () => directory.stream,
      selectCommand: (id) => fail('Unexpected default change'),
      reorderCommand: (ids) {
        attempts.add(ids.map((id) => id.value).toList());
        return attempts.length == 1 ? firstRequest.future : secondRequest.future;
      },
      create: ({required label, required color, required icon}) => fail('Unexpected addition'),
      edit: (id, {label, color, icon}) => fail('Unexpected edit'),
      removeCommand: (id, {replacement}) => fail('Unexpected deletion'),
    );
    addTearDown(manager.close);
    directory.add((bookmarks: [first, removed, last], selected: first.id));
    final work = manager.reorder([last, removed, first]);
    expect(manager.state.items, [last, removed, first]);
    directory.add((bookmarks: [first, renamed, added], selected: first.id));
    expect(manager.state.items, [renamed, first, added]);
    firstRequest.completeError(WriteFailure.stale);
    await work;
    expect(manager.state.items, [first, renamed, added]);
    expect(manager.state.mutation, isA<BookmarkMutation$ReorderFailure>());
    final retry = manager.retryReorder();
    expect(manager.state.items, [renamed, first, added]);
    directory.add((bookmarks: [renamed, first, added], selected: first.id));
    secondRequest.complete();
    await retry;
    expect(manager.state.optimistic, isNull);
    expect(manager.state.items, [renamed, first, added]);
    expect(attempts, [
      [last.id, removed.id, first.id],
      [last.id, first.id, added.id],
    ]);
  });
}
