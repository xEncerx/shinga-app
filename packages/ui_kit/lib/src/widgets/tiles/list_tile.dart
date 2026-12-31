import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A connected set of rows. The parent owns joins and surface geometry.
class SaListGroup extends StatelessWidget {
  /// A short, embedded list.
  const SaListGroup({required List<Widget> this._children, super.key})
    : _builder = null,
      _count = null;

  /// A scrolling list that builds visible rows on demand.
  const SaListGroup.builder({
    required IndexedWidgetBuilder itemBuilder,
    required int itemCount,
    super.key,
  }) : _builder = itemBuilder,
       _count = itemCount,
       _children = null;

  /// Connects a row inside an externally managed list, such as a reorderable list.
  static Widget row({required int index, required int count, required Widget child, Key? key}) =>
      Padding(
        key: key,
        padding: EdgeInsets.only(bottom: index == count - 1 ? 0 : AppSpacing.s2),
        child: _GroupRow(index: index, count: count, child: child),
      );
  final List<Widget>? _children;
  final IndexedWidgetBuilder? _builder;
  final int? _count;

  @override
  Widget build(BuildContext context) {
    if (_children case final rows?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.s2,
        children: [
          for (var i = 0; i < rows.length; i++)
            _GroupRow(index: i, count: rows.length, child: rows[i]),
        ],
      );
    }
    return CustomScrollView(
      slivers: [SaSliverListGroup(itemCount: _count!, itemBuilder: _builder!)],
    );
  }
}

/// Lazy connected rows in a page that already owns its scroll view.
class SaSliverListGroup extends StatelessWidget {
  /// Builds only visible rows and the viewport cache.
  const SaSliverListGroup({required this.itemCount, required this.itemBuilder, super.key});

  /// Number of connected rows.
  final int itemCount;

  /// Supplies a tile, with joins assigned by the group.
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => SliverList.separated(
    itemCount: itemCount,
    separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s2),
    itemBuilder: (context, index) =>
        _GroupRow(index: index, count: itemCount, child: itemBuilder(context, index)),
  );
}

class _GroupRow extends InheritedWidget {
  const _GroupRow({required this.index, required this.count, required super.child});

  const _GroupRow.reset({required super.child}) : index = 0, count = 0;
  final int index;
  final int count;

  BorderRadius? get radius => count == 0
      ? null
      : BorderRadius.vertical(
          top: Radius.circular(index == 0 ? AppRadius.r20 : AppRadius.r4),
          bottom: Radius.circular(index == count - 1 ? AppRadius.r20 : AppRadius.r4),
        );

  @override
  bool updateShouldNotify(_GroupRow oldWidget) =>
      oldWidget.index != index || oldWidget.count != count;
}

/// A single disclosure surface, standalone or joined to a [SaListGroup].
class SaExpansionTile extends StatefulWidget {
  /// With an external [controller], its current value takes precedence.
  const SaExpansionTile({
    required this.title,
    required this.children,
    this.leading,
    this.subtitle,
    this.initiallyExpanded = false,
    this.controller,
    this.maintainState = false,
    super.key,
  });

  /// Primary header.
  final Widget title;

  /// Optional header icon.
  final Widget? leading;

  /// Optional supporting information.
  final Widget? subtitle;

  /// Content revealed below the header.
  final List<Widget> children;

  /// Initial state when no controller is provided.
  final bool initiallyExpanded;

  /// Borrowed expansion state.
  final ExpansibleController? controller;

  /// Keep child state alive while collapsed.
  final bool maintainState;

  @override
  State<SaExpansionTile> createState() => _SaExpansionTileState();
}

class _SaExpansionTileState extends State<SaExpansionTile> {
  late ExpansibleController _controller;
  // Expansible restores the nearest PageStorage entry before consulting its
  // controller. Keep that restoration local to this tile's lifetime.
  final _storage = PageStorageBucket();

  void _attach(bool expanded) {
    _controller = widget.controller ?? ExpansibleController();
    if (widget.controller == null && expanded) _controller.expand();
  }

  @override
  void initState() {
    super.initState();
    _attach(widget.initiallyExpanded);
  }

  @override
  void didUpdateWidget(SaExpansionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    final expanded = _controller.isExpanded;
    if (oldWidget.controller == null) _controller.dispose();
    _attach(expanded);
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final group = context.dependOnInheritedWidgetOfExactType<_GroupRow>();
    return Material(
      color: context.colors.surfaceContainer,
      borderRadius: group?.radius ?? BorderRadius.circular(AppRadius.r20),
      clipBehavior: Clip.antiAlias,
      child: _GroupRow.reset(
        child: PageStorage(
          bucket: _storage,
          child: Expansible(
            controller: _controller,
            maintainState: widget.maintainState,
            animationStyle: AnimationStyle(
              duration: AppMotion.feedback(context),
              curve: AppMotion.curve,
            ),
            headerBuilder: (context, animation) => Semantics(
              expanded: _controller.isExpanded,
              child: SaListTile(
                leading: widget.leading,
                title: widget.title,
                subtitle: widget.subtitle,
                onTap: _controller.toggle,
                trailing: Transform.rotate(
                  angle: AppMotion.curve.transform(animation.value) * math.pi,
                  child: const SaIcon(icon: AppIcons.expand),
                ),
              ),
            ),
            bodyBuilder: (context, _) => ExcludeFocus(
              excluding: !_controller.isExpanded,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Plain by default, or connected inside a [SaListGroup].
class SaListTile extends StatelessWidget {
  /// A row inheriting its enclosing group.
  const SaListTile({
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.contentPadding,
    this.tileColor,
    this.borderRadius,
    this.enabled = true,
    this.constraints,
    this.onTap,
    this.onLongPress,
    super.key,
  }) : _standalone = false;

  /// An independent row with its own surface.
  const SaListTile.standalone({
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.contentPadding,
    this.tileColor,
    this.borderRadius,
    this.enabled = true,
    this.constraints,
    this.onTap,
    this.onLongPress,
    super.key,
  }) : _standalone = true;
  final bool _standalone;

  /// Leading visual.
  final Widget? leading;

  /// Primary label.
  final Widget? title;

  /// Supporting text.
  final Widget? subtitle;

  /// Trailing value or control.
  final Widget? trailing;

  /// Optional inset override.
  final EdgeInsetsGeometry? contentPadding;

  /// Corner override for ungrouped rows.
  final double? borderRadius;

  /// Whether gestures are allowed.
  final bool enabled;

  /// Optional state-specific surface.
  final Color? tileColor;

  /// Optional external constraints.
  final BoxConstraints? constraints;

  /// Primary action.
  final VoidCallback? onTap;

  /// Secondary gesture.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final group = context.dependOnInheritedWidgetOfExactType<_GroupRow>();
    final colors = context.colors;
    final radius = group?.radius ?? BorderRadius.circular(borderRadius ?? AppRadius.r20);
    final fill =
        tileColor ??
        (_standalone || group?.radius != null ? colors.surfaceContainer : Colors.transparent);
    final density = Theme.of(context).visualDensity;
    final padding =
        contentPadding ??
        EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: density.vertical < 0 ? AppSpacing.s8 : AppSpacing.s12,
        );
    final primary = enabled ? colors.onSurface : Theme.of(context).disabledColor;
    final secondary = enabled ? colors.onSurfaceVariant : primary;
    return ConstrainedBox(
      constraints: constraints ?? const BoxConstraints(),
      child: Material(
        color: fill,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          child: Padding(
            padding: padding,
            child: Row(
              spacing: AppSpacing.s12,
              children: [
                if (leading case final start?)
                  IconTheme.merge(
                    data: IconThemeData(size: 24, color: primary),
                    child: start,
                  ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.s2,
                    children: [
                      if (title case final text?)
                        DefaultTextStyle(
                          style: AppTextStyle.titleSmall.copyWith(color: primary),
                          child: text,
                        ),
                      if (subtitle case final description?)
                        DefaultTextStyle(
                          style: AppTextStyle.bodyMedium.copyWith(color: secondary),
                          child: description,
                        ),
                    ],
                  ),
                ),
                if (trailing case final end?)
                  IconTheme.merge(
                    data: IconThemeData(size: 20, color: secondary),
                    child: DefaultTextStyle(
                      style: AppTextStyle.bodyMedium.copyWith(color: secondary),
                      child: end,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
