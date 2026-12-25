import 'package:flutter/widgets.dart';

/// Exposes the space occupied by the navigation island to descendant pages.
///
/// The shell provides this scope around the active route, including the height
/// of the floating bottom island and the width of the leading rail column.
/// `SaNavigationScaffold` reserves this space for floating action buttons and
/// snack bars without shortening the body's viewport. Body content consumes
/// the bottom safe-area padding according to its scrolling behavior.
class SaNavigationInset extends InheritedWidget {
  /// Creates a navigation inset scope.
  const SaNavigationInset({
    required this.bottom,
    required this.leading,
    required super.child,
    super.key,
  });

  /// Total bottom space occupied by navigation chrome, including any system
  /// inset absorbed by it. Zero when there is no bottom navigation.
  final double bottom;

  /// Space occupied by the leading navigation rail column. Zero when there is
  /// no leading navigation.
  final double leading;

  /// Returns the closest navigation inset scope, if any.
  static SaNavigationInset? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SaNavigationInset>();

  /// Returns the bottom navigation inset, or zero outside a navigation shell.
  static double bottomOf(BuildContext context) => maybeOf(context)?.bottom ?? 0;

  /// Returns the leading navigation inset, or zero outside a navigation shell.
  static double leadingOf(BuildContext context) => maybeOf(context)?.leading ?? 0;

  @override
  bool updateShouldNotify(SaNavigationInset oldWidget) =>
      bottom != oldWidget.bottom || leading != oldWidget.leading;
}
