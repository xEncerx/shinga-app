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
    transitionDuration: AppMotion.feedback(context),
    transitionBuilder: (_, _, _, child) => child,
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
class SaAdaptiveSurface extends StatefulWidget {
  /// Creates an [SaAdaptiveSurface] widget.
  const SaAdaptiveSurface({
    required this.title,
    required this.closeLabel,
    required this.content,
    this.actions = const [],
    this.drawerWidth = 400,
    this.contentIsScrollable = false,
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

  /// Whether the content manages its own scrolling.
  final bool contentIsScrollable;

  @override
  State<SaAdaptiveSurface> createState() => _SaAdaptiveSurfaceState();
}

class _SaAdaptiveSurfaceState extends State<SaAdaptiveSurface> with SingleTickerProviderStateMixin {
  final GlobalKey<State<StatefulWidget>> _panelKey = GlobalKey();

  late final AnimationController _drag = AnimationController(vsync: this);

  bool _closing = false;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _updateDrag(double delta, {required bool horizontal}) {
    if (_closing) return;

    final size = _panelKey.currentContext?.size;
    if (size == null) return;
    final extent = horizontal ? size.width : size.height;
    if (extent <= 0) return;

    _drag.value = (_drag.value + delta / extent).clamp(0.0, 1.0);
  }

  void _endDrag(double velocity) {
    if (_closing) return;

    if (_drag.value >= 0.25 || velocity >= 800) {
      _closing = true;
      Navigator.of(context).pop();
    } else {
      _restorePosition();
    }
  }

  void _restorePosition() {
    if (_closing) return;

    _drag.animateBack(0, duration: AppMotion.feedback(context), curve: AppMotion.curve);
  }

  Widget _buildHeader(BuildContext context, bool wide) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Phone: swipe down.
      onVerticalDragUpdate: wide
          ? null
          : (details) => _updateDrag(
              details.primaryDelta ?? 0,
              horizontal: false,
            ),
      onVerticalDragEnd: wide ? null : (details) => _endDrag(details.primaryVelocity ?? 0),
      onVerticalDragCancel: wide ? null : _restorePosition,
      // Desktop: swipe right.
      onHorizontalDragUpdate: wide
          ? (details) => _updateDrag(
              details.primaryDelta ?? 0,
              horizontal: true,
            )
          : null,
      onHorizontalDragEnd: wide ? (details) => _endDrag(details.primaryVelocity ?? 0) : null,
      onHorizontalDragCancel: wide ? _restorePosition : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!wide)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.s12),
              child: SizedBox(
                width: 36,
                height: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.outlineVariant,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.s12),
            child: Row(
              children: [
                Expanded(
                  child: SaText(
                    widget.title,
                    style: AppTextStyle.titleMedium,
                  ),
                ),
                SaIconButton.standard(
                  tooltip: widget.closeLabel,
                  icon: AppIcons.close,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final routeAnimation =
        ModalRoute.of(context)?.animation ?? const AlwaysStoppedAnimation<double>(1);

    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = AppMotion.feedback(context);
    return AnimatedPadding(
      duration: duration,
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        bottom: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= AppBreakpoints.tablet;

            return AnimatedAlign(
              duration: duration,
              curve: AppMotion.curve,
              alignment: wide ? Alignment.centerRight : Alignment.bottomCenter,
              child: SizedBox(
                width: wide
                    ? widget.drawerWidth.clamp(0.0, constraints.maxWidth)
                    : constraints.maxWidth,
                height: wide ? constraints.maxHeight : null,
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    routeAnimation,
                    _drag,
                  ]),
                  builder: (context, child) {
                    final progress = reduced
                        ? 1.0
                        : AppMotion.curve.transform(routeAnimation.value);
                    final offset = 1.0 - progress * (1.0 - _drag.value);
                    return FractionalTranslation(
                      translation: wide ? Offset(offset, 0) : Offset(0, offset),
                      child: child,
                    );
                  },
                  child: Material(
                    key: _panelKey,
                    color: context.colors.surface,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(AppRadius.r28),
                      topRight: Radius.circular(wide ? 0 : AppRadius.r28),
                      bottomLeft: Radius.circular(wide ? AppRadius.r28 : 0),
                    ),
                    child: SafeArea(
                      left: false,
                      top: false,
                      child: Column(
                        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
                        children: [
                          _buildHeader(context, wide),
                          Flexible(
                            fit: wide ? FlexFit.tight : FlexFit.loose,
                            child: widget.contentIsScrollable
                                ? widget.content
                                : SingleChildScrollView(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.s12,
                                    ),
                                    child: widget.content,
                                  ),
                          ),
                          if (widget.actions.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(
                                AppSpacing.s12,
                              ),
                              child: OverflowBar(
                                spacing: AppSpacing.s8,
                                overflowSpacing: AppSpacing.s8,
                                alignment: MainAxisAlignment.end,
                                overflowAlignment: OverflowBarAlignment.end,
                                children: widget.actions,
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
        ),
      ),
    );
  }
}
