import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/home/presentation/view/app_shell_page.dart';

class _ActivePage extends StatefulWidget {
  const _ActivePage();
  @override
  State<_ActivePage> createState() => _ActivePageState();
}

class _ActivePageState extends State<_ActivePage> {
  int value = 0;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => value++),
    child: Text('count $value'),
  );
}

void main() {
  testWidgets('switching shell layout retains active page state', (tester) async {
    Widget shell(bool wide) => MaterialApp(
      home: HomeAdaptiveShell(
        wide: wide,
        wideNavigation: const SizedBox(width: 40, child: Text('wide navigation')),
        narrowNavigation: const SizedBox(height: 40, child: Text('narrow navigation')),
        child: const _ActivePage(),
      ),
    );
    await tester.pumpWidget(shell(false));
    await tester.tap(find.text('count 0'));
    await tester.pump();
    await tester.pumpWidget(shell(true));
    expect(find.text('count 1'), findsOneWidget);
    expect(find.text('wide navigation'), findsOneWidget);
    await tester.pumpWidget(shell(false));
    expect(find.text('count 1'), findsOneWidget);
    expect(find.text('narrow navigation'), findsOneWidget);
  });
}
