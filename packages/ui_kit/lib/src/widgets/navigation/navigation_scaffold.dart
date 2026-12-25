import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/navigation/navigation_inset.dart';

/// A page scaffold whose content can paint behind the shell's navigation island.
///
/// Reserves the shell's bottom inset for floating action buttons and snack bars,
/// while extending [body] behind that transparent reservation. The body receives
/// the occupied height through `MediaQuery.padding.bottom`.
///
/// Use `SafeArea` around non-scrolling content and inside a scroll view's content,
/// or `SliverSafeArea` around its slivers. Do not wrap the whole scroll viewport
/// in a bottom safe area: it must remain free to paint behind the island.
class SaNavigationScaffold extends StatelessWidget {
  /// Creates a page that participates in the nearest [SaNavigationInset] scope.
  const SaNavigationScaffold({
    required this.body,
    super.key,
    this.appBar,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
  });

  /// Content that paints underneath the navigation island.
  final Widget body;

  /// The page's top application bar.
  final PreferredSizeWidget? appBar;

  /// The page action, positioned above the navigation island.
  final Widget? floatingActionButton;

  /// Placement of [floatingActionButton] within the reserved page geometry.
  final FloatingActionButtonLocation? floatingActionButtonLocation;

  @override
  Widget build(BuildContext context) {
    final navigationInset = SaNavigationInset.bottomOf(context);

    return Scaffold(
      extendBody: true,
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: navigationInset > 0 ? SizedBox(height: navigationInset) : null,
      body: body,
    );
  }
}
