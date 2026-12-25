import 'package:flutter/widgets.dart';
import 'package:ui_kit/ui_kit.dart';

/// A destination displayed by [SaNavigationBar] or [SaNavigationRail].
@immutable
class SaNavigationItem {
  /// Creates a navigation destination.
  const SaNavigationItem({
    required this.icon,
    required this.label,
    this.semanticsLabel,
    this.decorateIcon,
  });

  /// The icon shown for this destination.
  final SaIconSource icon;

  /// The label shown when the destination is selected and labels are enabled.
  ///
  /// Also used as the accessibility label unless [semanticsLabel] is set.
  final String label;

  /// An optional accessibility label overriding [label].
  final String? semanticsLabel;

  /// Optionally decorates the themed icon, for example with a badge.
  ///
  /// The navigation widget retains icon sizing, colors and selection state.
  final Widget Function(Widget icon)? decorateIcon;
}
