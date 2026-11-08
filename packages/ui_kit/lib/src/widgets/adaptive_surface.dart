import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Opens a modal phone bottom sheet or tablet/desktop right drawer.
///
/// The route and content subtree are retained across live breakpoint changes.
/// Callbacks and the caller determine the result; barrier, Escape, and close
/// dismiss without invoking action callbacks. The initiating focus is restored
/// after dismissal when it is still attached and focusable.
Future<T?> showSaAdaptiveSurface<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required String barrierLabel,
}) async {
  final previousFocus = FocusManager.instance.primaryFocus;
  final result = await showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    pageBuilder: (context, _, _) => builder(context),
  );
  if (previousFocus?.context != null && previousFocus!.canRequestFocus) {
    previousFocus.requestFocus();
  }
  return result;
}

/// Generic adaptive modal composition with scrollable content and fixed actions.
///
/// Phone sheets fit their content up to the available safe-area and keyboard
/// bounds; drawers fill the available height. Use with [showSaAdaptiveSurface].
/// Content must not supply its own Expanded inside the scroll view.
class SaAdaptiveSurface extends StatelessWidget {
  /// Creates an [SaAdaptiveSurface] widget.
  const SaAdaptiveSurface({
    required this.title,
    required this.closeLabel,
    required this.content,
    this.actions = const [],
    this.drawerWidth = 480,
    super.key,
  });

  /// Surface title text.
  final String title;

  /// Tooltip text for dismissing the surface.
  final String closeLabel;

  /// Content displayed in the scrollable area.
  final Widget content;

  /// Actions kept visible above keyboard insets.
  final List<Widget> actions;

  /// Maximum drawer width on tablet and desktop layouts.
  final double drawerWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= AppBreakpoints.tablet;
      return AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: Align(
            alignment: wide ? Alignment.centerRight : Alignment.bottomCenter,
            child: SizedBox(
              width: wide ? drawerWidth : constraints.maxWidth,
              height: wide ? constraints.maxHeight : null,
              child: Material(
                color: context.colors.surface,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(AppRadius.l),
                  topRight: Radius.circular(wide ? 0 : AppRadius.l),
                  bottomLeft: Radius.circular(wide ? AppRadius.l : 0),
                ),
                child: Column(
                  mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.m),
                      child: Row(
                        children: [
                          Expanded(child: SaText(title, style: AppTextStyle.title)),
                          SaIconButton(
                            tooltip: closeLabel,
                            icon: const SaIcon(icon: SaIconSource.material(Icons.close)),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      fit: wide ? FlexFit.tight : FlexFit.loose,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(AppSpacing.m),
                        child: content,
                      ),
                    ),
                    if (actions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.m),
                        child: Row(
                          spacing: AppSpacing.s,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: actions,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
