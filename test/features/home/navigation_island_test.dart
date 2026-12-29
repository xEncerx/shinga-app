import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/home/presentation/view/app_shell_page.dart';
import 'package:ui_kit/ui_kit.dart';

List<SaNavigationItem> _items() => const [
  SaNavigationItem(
    icon: SaIconSource.material(Icons.home_rounded),
    label: 'Home',
  ),
  SaNavigationItem(
    icon: SaIconSource.material(Icons.favorite_rounded),
    label: 'Library',
  ),
  SaNavigationItem(
    icon: SaIconSource.material(Icons.extension_rounded),
    label: 'Plugins',
  ),
];

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(useMaterial3: true),
  home: child,
);

void main() {
  testWidgets('bottom island expands the selected label and reports taps', (
    tester,
  ) async {
    var selected = 0;
    final taps = <int>[];
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            bottomNavigationBar: SaNavigationBar(
              selectedIndex: selected,
              onSelected: (index) {
                taps.add(index);
                setState(() => selected = index);
              },
              items: _items(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final home = tester.getRect(find.bySemanticsLabel('Home'));
    final library = tester.getRect(find.bySemanticsLabel('Library'));
    expect(home.width, greaterThan(library.width));
    expect(home.height, 48);
    expect(library.height, 48);

    await tester.tap(find.bySemanticsLabel('Library'));
    await tester.pumpAndSettle();

    expect(taps, [1]);
    expect(
      tester.getRect(find.bySemanticsLabel('Library')).width,
      greaterThan(tester.getRect(find.bySemanticsLabel('Home')).width),
    );
  });

  testWidgets('bottom island respects system safe area', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(
      left: 8,
      right: 8,
      bottom: 24,
    );
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        Scaffold(
          bottomNavigationBar: SaNavigationBar(
            selectedIndex: 0,
            onSelected: (_) {},
            items: _items(),
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scroll = find.descendant(
      of: find.byType(SaNavigationBar),
      matching: find.byType(SingleChildScrollView),
    );
    final island = find.ancestor(of: scroll, matching: find.byType(Material)).first;
    final rect = tester.getRect(island);

    expect(rect.bottom, lessThanOrEqualTo(800 - 24 - 12 + 0.01));
    expect(rect.left, greaterThanOrEqualTo(8));
    expect(rect.right, lessThanOrEqualTo(400 - 8 + 0.01));
  });

  testWidgets('bottom island can highlight without expanding labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          bottomNavigationBar: SaNavigationBar(
            selectedIndex: 0,
            showSelectedLabel: false,
            onSelected: (_) {},
            items: _items(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final home = tester.getRect(find.bySemanticsLabel('Home'));
    final library = tester.getRect(find.bySemanticsLabel('Library'));
    expect(home.width, library.width);
    expect(home.height, 48);
  });

  testWidgets('overflowing destinations share the island viewport edges', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(200, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        Scaffold(
          bottomNavigationBar: SaNavigationBar(
            selectedIndex: 2,
            showScrim: false,
            onSelected: (_) {},
            items: _items(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scroll = find.descendant(
      of: find.byType(SaNavigationBar),
      matching: find.byType(SingleChildScrollView),
    );
    final material = find.ancestor(of: scroll, matching: find.byType(Material)).first;
    final materialRect = tester.getRect(material);
    final scrollRect = tester.getRect(scroll);

    expect(scrollRect.left, materialRect.left);
    expect(scrollRect.right, materialRect.right);
    expect(tester.widget<Material>(material).clipBehavior, Clip.antiAlias);
  });

  testWidgets('page bottom bar spacer keeps FAB above the bottom island', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(476, 681);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        HomeAdaptiveShell(
          wide: false,
          wideNavigation: const SizedBox.shrink(),
          narrowNavigation: SaNavigationBar(
            selectedIndex: 0,
            onSelected: (_) {},
            items: const [
              SaNavigationItem(
                icon: SaIconSource.material(Icons.home_rounded),
                label: 'Home',
              ),
            ],
          ),
          child: Builder(
            builder: (context) {
              final inset = SaNavigationInset.bottomOf(context);
              return Scaffold(
                bottomNavigationBar: inset > 0 ? SizedBox(height: inset) : null,
                floatingActionButton: SaFloatingActionButton(
                  onPressed: () {},
                  child: const SaIcon(
                    icon: SaIconSource.material(Icons.add_rounded),
                  ),
                ),
                body: const SizedBox.expand(),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final nav = tester.getRect(find.byType(SaNavigationBar));
    final fab = tester.getRect(find.byType(SaFloatingActionButton));
    expect(fab.bottom, lessThanOrEqualTo(nav.top - 16 + 0.01));
    expect(fab.right, lessThanOrEqualTo(476 - 16 + 0.01));
  });

  testWidgets('compact rail preserves width and decoration when selecting a tab', (
    tester,
  ) async {
    var selected = 1;
    const badgeKey = ValueKey<String>('badge');
    final items = [
      ..._items(),
      SaNavigationItem(
        icon: const SaIconSource.material(Icons.settings_rounded),
        label: 'Settings',
        decorateIcon: (icon) => KeyedSubtree(key: badgeKey, child: icon),
      ),
    ];
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Center(
              child: SaNavigationRail(
                selectedIndex: selected,
                onSelected: (index) => setState(() => selected = index),
                items: items,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rail = find.byType(SaNavigationRail);
    final width = tester.getSize(rail).width;
    final library = tester.getSize(find.bySemanticsLabel('Library'));
    expect(library, tester.getSize(find.bySemanticsLabel('Home')));
    expect(find.byKey(badgeKey), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    expect(selected, 3);
    expect(tester.getSize(rail).width, width);
    expect(tester.getSize(find.bySemanticsLabel('Settings')), library);
    expect(find.byKey(badgeKey), findsOneWidget);
  });
}
