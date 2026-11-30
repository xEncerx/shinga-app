import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/browser/widgets/library_bookmark_icon_dialog.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_bookmark_dialog.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

void main() {
  testWidgets('bookmark completion removes its own dialog, not a newer route', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final save = Completer<void>();
    late BuildContext pageContext;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) {
              pageContext = context;
              return const Scaffold(body: Text('Detail page'));
            },
          ),
        ),
      ),
    );
    showDialog<void>(
      context: pageContext,
      builder: (_) => TitleDetailBookmarkDialog(
        bookmarks: const [
          LibraryBookmark(
            id: 'custom',
            builtinKey: null,
            nameOverride: 'Reading list',
            argb: 0xff2196f3,
            iconKey: BookmarkIcon.book,
            order: 0,
            revision: 1,
          ),
        ],
        loading: false,
        selectedId: null,
        entryId: null,
        onRemove: (_) async {},
        onSelect: (_) => save.future,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reading list'));
    await tester.pump();
    navigator.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Newer route')),
      ),
    );
    await tester.pumpAndSettle();
    save.complete();
    await tester.pumpAndSettle();
    expect(find.text('Newer route'), findsOneWidget);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Detail page'), findsOneWidget);
    expect(find.text('Reading list'), findsNothing);
  });

  testWidgets('icon picker updates labels with locale and returns the chosen icon', (tester) async {
    final originalLocale = LocaleSettings.currentLocale;
    addTearDown(() => LocaleSettings.setLocale(originalLocale));
    await LocaleSettings.setLocale(AppLocale.en);
    BookmarkIcon? selected;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    selected = await showDialog<BookmarkIcon>(
                      context: context,
                      builder: (_) =>
                          const LibraryBookmarkIconDialog(selectedIcon: BookmarkIcon.book),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.byTooltip('Folder')).getSemanticsData().tooltip, 'Folder');
      final localeChange = LocaleSettings.setLocale(AppLocale.ru);
      await tester.pumpAndSettle();
      await localeChange;
      expect(tester.getSemantics(find.byTooltip('Папка')).getSemanticsData().tooltip, 'Папка');
      expect(find.byTooltip('Folder'), findsNothing);
      await tester.tap(find.byTooltip('Папка'));
      await tester.pumpAndSettle();
      expect(selected, BookmarkIcon.folder);
    } finally {
      semantics.dispose();
    }
  });
}
