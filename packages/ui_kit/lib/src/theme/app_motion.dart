import 'package:material_ui/material_ui.dart';

/// Short, restrained control transitions.
abstract final class AppMotion {
  /// Standard deceleration for local feedback.
  static const Curve curve = Curves.easeOutCubic;

  /// Suppress nonessential motion when requested by the system.
  static Duration feedback(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 150);
}
