import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// One labeled choice in a floating action menu, ordered from top to bottom.
typedef SaFloatingActionItem<T extends Object> = ({T value, SaIconSource icon, String label});

/// A compact add button that expands into a modal stack of actions above it.
class SaFloatingActionMenu<T extends Object> extends StatefulWidget {
  /// Place at the trailing edge of the workspace, with room above for choices.
  const SaFloatingActionMenu({
    required this.tooltip,
    required this.closeTooltip,
    required this.items,
    required this.onSelected,
    super.key,
  });

  /// Accessible name when collapsed.
  final String tooltip;

  /// Accessible name of the expanded close control.
  final String closeTooltip;

  /// Short list of available actions.
  final List<SaFloatingActionItem<T>> items;

  /// Receives one selection after the menu closes. Null disables the menu.
  final ValueChanged<T>? onSelected;

  /// Reserved extent of the collapsed action.
  static const double size = 56;

  @override
  State<SaFloatingActionMenu<T>> createState() => _SaFloatingActionMenuState<T>();
}

class _SaFloatingActionMenuState<T extends Object> extends State<SaFloatingActionMenu<T>> {
  RawDialogRoute<T>? _menu;

  void _dismiss() {
    final route = _menu;
    if (route == null) return;
    _menu = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator!.removeRoute(route);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The trigger may have moved or changed direction while the menu was open.
    _dismiss();
  }

  @override
  void didUpdateWidget(SaFloatingActionMenu<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onSelected == null || widget.items.isEmpty) _dismiss();
  }

  @override
  void dispose() {
    _dismiss();
    super.dispose();
  }

  Future<void> _open() async {
    if (_menu != null) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final trigger = context.findRenderObject()! as RenderBox;
    final rect = trigger.localToGlobal(Offset.zero, ancestor: overlay) & trigger.size;
    final items = widget.items;
    final close = widget.closeTooltip;
    final route = RawDialogRoute<T>(
      barrierColor: context.colors.scrim.withValues(alpha: .24),
      barrierLabel: close,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      transitionDuration: AppMotion.feedback(context),
      transitionBuilder: (_, _, _, child) => child,
      pageBuilder: (context, animation, _) => _FloatingChoices<T>(
        anchor: rect,
        items: items,
        close: close,
        animation: animation,
      ),
    );
    _menu = route;
    final value = await navigator.push(route);
    if (!mounted || _menu != route) return;
    _menu = null;
    if (value != null && widget.items.any((item) => item.value == value)) {
      widget.onSelected?.call(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    MediaQuery.sizeOf(context);
    MediaQuery.viewInsetsOf(context);
    Directionality.of(context);
    return SaFloatingActionButton(
      tooltip: widget.tooltip,
      onPressed: widget.onSelected == null || widget.items.isEmpty ? null : _open,
      child: const SaIcon(icon: AppIcons.add),
    );
  }
}

class _FloatingChoices<T extends Object> extends StatelessWidget {
  const _FloatingChoices({
    required this.anchor,
    required this.items,
    required this.close,
    required this.animation,
  });

  final Rect anchor;
  final List<SaFloatingActionItem<T>> items;
  final String close;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final view = MediaQuery.sizeOf(context);
    final progress = animation.drive(CurveTween(curve: AppMotion.curve));
    void finish([T? value]) {
      if (ModalRoute.isCurrentOf(context) == true) Navigator.pop(context, value);
    }

    return Stack(
      children: [
        Positioned(
          top: MediaQuery.paddingOf(context).top + AppSpacing.s8,
          bottom: view.height - anchor.top + AppSpacing.s12,
          left: rtl ? anchor.left : AppSpacing.s16,
          right: rtl ? AppSpacing.s16 : view.width - anchor.right,
          child: Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: SingleChildScrollView(
              reverse: true,
              hitTestBehavior: HitTestBehavior.deferToChild,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: AppSpacing.s8,
                children: [
                  for (final (index, item) in items.indexed)
                    SlideTransition(
                      position: progress.drive(Tween(begin: const Offset(0, .5), end: Offset.zero)),
                      child: FadeTransition(
                        opacity: progress,
                        child: SaButton.tonal(
                          autofocus: index == 0,
                          size: SaButtonSize.large,
                          icon: item.icon,
                          label: SaText(item.label),
                          onPressed: () => finish(item.value),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: anchor,
          child: SaFloatingActionButton(
            tooltip: close,
            onPressed: finish,
            child: RotationTransition(
              turns: progress.drive(Tween<double>(begin: 0, end: .125)),
              child: const SaIcon(icon: AppIcons.add),
            ),
          ),
        ),
      ],
    );
  }
}
