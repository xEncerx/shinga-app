import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps both sections mounted while switching between one and two columns.
final class PluginSettingsLayout extends StatelessWidget {
  /// Creates the responsive plugin settings surface.
  const PluginSettingsLayout({required this.information, required this.settings, super.key});

  /// User-facing identity and signature details.
  final Widget information;

  /// The settings form and its recovery state.
  final Widget settings;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(AppSpacing.s16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= AppBreakpoints.desktop;
            final width = wide ? (constraints.maxWidth - AppSpacing.s24) / 2 : constraints.maxWidth;
            return Flex(
              direction: wide ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.s12,
              children: [
                SizedBox(width: width, child: information),
                SizedBox(width: width, child: settings),
              ],
            );
          },
        ),
      ),
    ),
  );
}
