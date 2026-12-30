import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// The form stays in the same viewport across width changes.
final class PluginSettingsLayout extends StatelessWidget {
  /// Omitting [settings] centers the information alone.
  const PluginSettingsLayout({required this.information, this.settings, this.actions, super.key});

  /// Builds compact or standalone installation controls.
  final Widget Function(bool wide) information;

  /// Editable parameters or initial recovery.
  final Widget? settings;

  /// Pinned actions above the scaffold's keyboard inset.
  final Widget? actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= AppBreakpoints.desktop;
        final inset = wide ? AppSpacing.s24 : AppSpacing.s16;
        final split = wide && settings != null;
        final info = information(wide);
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: settings == null
                  ? 480
                  : split
                  ? 1160
                  : 760,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.s24,
                children: [
                  if (split)
                    SizedBox(
                      width: 304,
                      child: SingleChildScrollView(
                        primary: false,
                        padding: EdgeInsets.symmetric(vertical: inset),
                        child: info,
                      ),
                    ),
                  Expanded(
                    key: const ValueKey('parameters'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            padding: EdgeInsets.symmetric(vertical: inset),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: AppSpacing.s24,
                              children: [
                                if (!split) info,
                                if (settings case final content?)
                                  KeyedSubtree(key: const ValueKey('editors'), child: content),
                              ],
                            ),
                          ),
                        ),
                        if (actions case final panel?)
                          ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: constraints.maxHeight * .48),
                            child: SingleChildScrollView(primary: false, child: panel),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
