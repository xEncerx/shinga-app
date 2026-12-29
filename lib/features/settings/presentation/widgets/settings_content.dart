import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Gives settings forms consistent scrolling, readable width, and outer spacing.
class SettingsContent extends StatelessWidget {
  /// Creates a settings content surface without constraining its height.
  const SettingsContent({required this.child, super.key});

  /// The page's sections and actions.
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: EdgeInsets.all(
        constraints.maxWidth >= AppBreakpoints.desktop ? AppSpacing.s24 : AppSpacing.s16,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    ),
  );
}
