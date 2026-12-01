import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';
import 'package:shinga/core/initialization/model/inherited_dependencies.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/application/library_bookmarks.dart';
import 'package:shinga/features/library/application/library_edits.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/domain/library_repository.dart';
import 'package:shinga/features/library/domain/library_sources.dart';
import 'package:shinga/features/library/presentation/widgets/catalog_titles.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

final class _Dependencies implements Dependencies {
  _Dependencies(this.library);
  @override
  final LibraryApplication library;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Repository implements LibraryRepository {
  final requests = <List<LibraryKey>>[];
  final streams = <StreamController<Map<LibraryKey, String>>>[];
  int cancellations = 0;

  @override
  Stream<Map<LibraryKey, String>> watchBookmarkRefs(List<LibraryKey> keys) {
    requests.add(keys);
    final stream = StreamController<Map<LibraryKey, String>>(onCancel: () => cancellations++);
    streams.add(stream);
    return stream.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Bookmarks implements LibraryBookmarks {
  int cancellations = 0;
  late final stream = StreamController<List<LibraryBookmark>>(onCancel: () => cancellations++);
  @override
  Stream<List<LibraryBookmark>> watch() => stream.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Edits implements LibraryEdits {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Assets implements LibraryAssets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Sources implements LibrarySources {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('catalog replaces bounded membership watch and releases both subscriptions', (
    tester,
  ) async {
    final repository = _Repository();
    final bookmarks = _Bookmarks();
    final library = LibraryApplication(
      repository: repository,
      sources: _Sources(),
      bookmarks: bookmarks,
      edits: _Edits(),
      assets: _Assets(),
      disposeLocal: () async {},
    );
    addTearDown(() async {
      for (final stream in repository.streams) {
        await stream.close();
      }
      await bookmarks.stream.close();
      await library.dispose();
    });
    final deps = _Dependencies(library);
    final locale = LocaleTag.tryParse('en')!;
    const source = SourceReference(pluginId: 'source', installationId: 'installation');
    CatalogTitlePreview item(String id) => CatalogTitlePreview(
      reference: SourceTitleReference(source, id),
      title: LocalizedText({locale: id}),
    );
    Widget root(CatalogTitlePreview preview) => TranslationProvider(
      child: InheritedDependencies(
        dependencies: deps,
        child: MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: CatalogTitles(
              items: [preview],
              child: CatalogTitleButton(item: preview, tile: true, onActivate: (_) {}),
            ),
          ),
        ),
      ),
    );
    final first = item('first');
    final second = item('second');
    await tester.pumpWidget(root(first));
    const firstKey = LibraryKey('source', 'first');
    expect(repository.requests.single, [firstKey]);
    bookmarks.stream.add(const [
      LibraryBookmark(
        id: 'bookmark',
        builtinKey: null,
        nameOverride: 'Saved label',
        argb: 0xff2196f3,
        iconKey: BookmarkIcon.book,
        order: 0,
        revision: 1,
      ),
    ]);
    repository.streams.single.add({firstKey: 'bookmark'});
    await tester.pump();
    expect(find.text('Saved label'), findsOneWidget);
    await tester.pumpWidget(root(second));
    expect(repository.cancellations, 1);
    expect(repository.requests.last, [const LibraryKey('source', 'second')]);
    expect(find.text('Saved label'), findsNothing);
    repository.streams.last.add({const LibraryKey('source', 'second'): 'bookmark'});
    await tester.pump();
    expect(find.text('Saved label'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(repository.cancellations, 2);
    expect(bookmarks.cancellations, 1);
  });
}
