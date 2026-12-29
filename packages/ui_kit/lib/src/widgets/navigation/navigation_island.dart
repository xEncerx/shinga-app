import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A floating horizontal navigation island for compact layouts.
///
/// The widget is designed to sit at the bottom of the screen. It paints a
/// subtle bottom scrim behind the island and lifts the island above the system
/// navigation inset. Selected destinations expand to show their label when
/// [showSelectedLabel] is true; otherwise selection is indicated by a pill.
class SaNavigationBar extends StatelessWidget {
  /// Creates a floating bottom navigation island.
  const SaNavigationBar({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
    this.showSelectedLabel = true,
    this.showScrim = true,
    this.style,
  });

  /// Destinations in display order.
  final List<SaNavigationItem> items;

  /// Index of the currently selected destination.
  final int selectedIndex;

  /// Called with the destination index when it is activated.
  final ValueChanged<int> onSelected;

  /// Whether the selected destination expands to show its label.
  final bool showSelectedLabel;

  /// Whether to paint the bottom scrim behind the island.
  final bool showScrim;

  /// Optional visual configuration. Defaults follow the active color scheme.
  final SaNavigationStyle? style;

  @override
  Widget build(BuildContext context) {
    final resolved = _ResolvedNavigationStyle.resolve(context, style);
    final content = Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s12),
      child: SafeArea(
        top: false,
        child: items.isEmpty
            ? const SizedBox.shrink()
            : _IslandSurface(
                style: resolved,
                axis: Axis.horizontal,
                child: showSelectedLabel
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (index, item) in items.indexed)
                            _SaNavigationDestination(
                              item: item,
                              selected: index == selectedIndex,
                              onTap: () => onSelected(index),
                              style: resolved,
                            ),
                        ],
                      )
                    : _FixedDestinations(
                        items: items,
                        selectedIndex: selectedIndex,
                        onSelected: onSelected,
                        style: resolved,
                        axis: Axis.horizontal,
                      ),
              ),
      ),
    );

    if (!showScrim) return content;

    final scrim = resolved.scrimColor.withValues(alpha: resolved.scrimOpacity);
    return SizedBox(
      width: double.infinity,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: resolved.scrimHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      scrim.withValues(alpha: 0),
                      scrim,
                    ],
                  ),
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );
  }
}

/// Rail geometry is independent of the selected destination.
enum SaNavigationRailMode {
  /// Icons with tooltips.
  compact,

  /// A caption below every icon.
  labeled,

  /// A leading icon and a persistent label in each row.
  expanded,
}

/// A floating vertical navigation island for wide layouts.
///
/// The island is designed to be placed on the leading edge and centered
/// vertically by its parent. It shares [SaNavigationItem] and
/// [SaNavigationStyle] with [SaNavigationBar].
class SaNavigationRail extends StatelessWidget {
  /// Creates a floating vertical navigation island.
  const SaNavigationRail({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
    this.mode = SaNavigationRailMode.compact,
    this.style,
  });

  /// Destinations in display order.
  final List<SaNavigationItem> items;

  /// Index of the currently selected destination.
  final int selectedIndex;

  /// Called with the destination index when it is activated.
  final ValueChanged<int> onSelected;

  /// How labels are presented for every destination.
  final SaNavigationRailMode mode;

  /// Optional visual configuration. Defaults follow the active color scheme.
  final SaNavigationStyle? style;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    assert(
      selectedIndex >= 0 && selectedIndex < items.length,
      'Select an existing rail destination.',
    );
    final resolved = _ResolvedNavigationStyle.resolve(context, style);
    final compact = mode == SaNavigationRailMode.compact;
    final width = switch (mode) {
      SaNavigationRailMode.compact => resolved.itemExtent,
      SaNavigationRailMode.labeled => 104.0,
      SaNavigationRailMode.expanded => 216.0,
    };
    return Padding(
      padding: resolved.margin,
      child: _IslandSurface(
        style: resolved,
        axis: Axis.vertical,
        rounded: !compact,
        child: SizedBox(
          width: width,
          child: _FixedDestinations(
            items: items,
            selectedIndex: selectedIndex,
            onSelected: onSelected,
            axis: Axis.vertical,
            mode: mode,
            style: resolved,
          ),
        ),
      ),
    );
  }
}

/// One pill moves inside the scrollable content, in logical reading order.
class _FixedDestinations extends StatelessWidget {
  const _FixedDestinations({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.axis,
    required this.style,
    this.mode = SaNavigationRailMode.compact,
  });

  final List<SaNavigationItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Axis axis;
  final SaNavigationRailMode mode;
  final _ResolvedNavigationStyle style;

  @override
  Widget build(BuildContext context) {
    final horizontal = axis == Axis.horizontal;
    final labeled = mode == SaNavigationRailMode.labeled;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : style.animationDuration;
    final position = items.length == 1 ? 0.0 : 2 * selectedIndex / (items.length - 1) - 1;
    final pill = DecoratedBox(
      decoration: ShapeDecoration(color: style.selectedColor, shape: const StadiumBorder()),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedAlign(
            duration: duration,
            curve: style.animationCurve,
            alignment: horizontal ? AlignmentDirectional(position, 0) : Alignment(0, position),
            child: FractionallySizedBox(
              widthFactor: horizontal ? 1 / items.length : 1,
              heightFactor: horizontal ? 1 : 1 / items.length,
              child: labeled
                  ? Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.s4),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(width: 56, height: 36, child: pill),
                      ),
                    )
                  : pill,
            ),
          ),
        ),
        Flex(
          direction: axis,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, item) in items.indexed)
              _FixedDestination(
                item: item,
                selected: index == selectedIndex,
                onTap: () => onSelected(index),
                mode: mode,
                style: style,
                duration: duration,
              ),
          ],
        ),
      ],
    );
  }
}

class _FixedDestination extends StatelessWidget {
  const _FixedDestination({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.mode,
    required this.style,
    required this.duration,
  });
  final SaNavigationItem item;
  final bool selected;
  final VoidCallback onTap;
  final SaNavigationRailMode mode;
  final _ResolvedNavigationStyle style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final labeled = mode == SaNavigationRailMode.labeled;
    final label = SaText(
      item.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.labelStyle.copyWith(
        color: selected
            ? (labeled ? context.colors.onSurface : style.selectedForegroundColor)
            : style.foregroundColor,
      ),
    );
    final icon = SaIcon(icon: item.icon, size: style.iconSize);
    final decorated = item.decorateIcon?.call(icon) ?? icon;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: item.semanticsLabel ?? item.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.r24),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(
              end: selected ? style.selectedForegroundColor : style.foregroundColor,
            ),
            duration: duration,
            curve: style.animationCurve,
            builder: (context, color, child) => IconTheme.merge(
              data: IconThemeData(color: color),
              child: child!,
            ),
            child: switch (mode) {
              SaNavigationRailMode.compact => Tooltip(
                message: item.label,
                excludeFromSemantics: true,
                child: SizedBox.square(
                  dimension: style.itemExtent,
                  child: Center(child: decorated),
                ),
              ),
              SaNavigationRailMode.expanded => ConstrainedBox(
                constraints: BoxConstraints(minHeight: style.itemExtent),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s12,
                    vertical: AppSpacing.s8,
                  ),
                  child: Row(
                    spacing: AppSpacing.s12,
                    children: [
                      decorated,
                      Expanded(child: label),
                    ],
                  ),
                ),
              ),
              SaNavigationRailMode.labeled => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: AppSpacing.s4),
                  SizedBox(height: 36, child: Center(child: decorated)),
                  label,
                  const SizedBox(height: AppSpacing.s8),
                ],
              ),
            },
          ),
        ),
      ),
    );
  }
}

class _IslandSurface extends StatelessWidget {
  const _IslandSurface({
    required this.style,
    required this.axis,
    required this.child,
    this.rounded = false,
  });
  final _ResolvedNavigationStyle style;
  final Axis axis;
  final Widget child;
  final bool rounded;

  @override
  Widget build(BuildContext context) {
    final side = BorderSide(color: style.outlineColor, width: 1);
    return Material(
      color: style.backgroundColor,
      elevation: style.elevation,
      shadowColor: style.shadowColor,
      surfaceTintColor: Colors.transparent,
      shape: rounded
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.r28), side: side)
          : StadiumBorder(side: side),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        primary: false,
        scrollDirection: axis,
        physics: const ClampingScrollPhysics(),
        padding: style.padding,
        child: child,
      ),
    );
  }
}

class _SaNavigationDestination extends StatefulWidget {
  const _SaNavigationDestination({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.style,
  });

  final SaNavigationItem item;
  final bool selected;
  final VoidCallback onTap;
  final _ResolvedNavigationStyle style;

  @override
  State<_SaNavigationDestination> createState() => _SaNavigationDestinationState();
}

class _SaNavigationDestinationState extends State<_SaNavigationDestination>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.style.animationDuration,
      value: widget.selected ? 1 : 0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = widget.style.animationDuration;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = widget.selected ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant _SaNavigationDestination oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.style.animationDuration;
    if (oldWidget.selected == widget.selected) {
      return;
    }

    final target = widget.selected ? 1.0 : 0.0;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion || widget.style.animationDuration == Duration.zero) {
      _controller.value = target;
    } else {
      _controller.animateTo(
        target,
        duration: widget.style.animationDuration,
        curve: widget.style.animationCurve,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final style = widget.style;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final progress = _controller.value;
        final background = Color.lerp(
          Colors.transparent,
          style.selectedColor,
          progress,
        )!;
        final foreground = Color.lerp(
          style.foregroundColor,
          style.selectedForegroundColor,
          progress,
        )!;
        final labelStyle = style.labelStyle.copyWith(color: foreground);
        final icon = SaIcon(
          icon: item.icon,
          size: style.iconSize,
          color: foreground,
        );
        final decoratedIcon = item.decorateIcon?.call(icon) ?? icon;

        return Semantics(
          container: true,
          button: true,
          selected: widget.selected,
          label: item.semanticsLabel ?? item.label,
          onTap: widget.onTap,
          excludeSemantics: true,
          child: Material(
            color: background,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap,
              excludeFromSemantics: true,
              customBorder: const StadiumBorder(),
              mouseCursor: SystemMouseCursors.click,
              splashFactory: NoSplash.splashFactory,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: style.itemExtent,
                  minHeight: style.itemExtent,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox(
                        width: style.iconSize,
                        height: style.itemExtent,
                        child: Center(child: decoratedIcon),
                      ),
                      ClipRect(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: progress,
                          heightFactor: 1,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: AppSpacing.s8,
                            ),
                            child: SaText(
                              item.label,
                              style: labelStyle,
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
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
}

final class _ResolvedNavigationStyle {
  const _ResolvedNavigationStyle({
    required this.backgroundColor,
    required this.selectedColor,
    required this.foregroundColor,
    required this.selectedForegroundColor,
    required this.outlineColor,
    required this.scrimColor,
    required this.scrimOpacity,
    required this.padding,
    required this.margin,
    required this.itemExtent,
    required this.iconSize,
    required this.labelStyle,
    required this.animationDuration,
    required this.animationCurve,
    required this.elevation,
    required this.scrimHeight,
    required this.shadowColor,
  });

  factory _ResolvedNavigationStyle.resolve(
    BuildContext context,
    SaNavigationStyle? style,
  ) {
    final base = style ?? const SaNavigationStyle();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return _ResolvedNavigationStyle(
      backgroundColor: base.backgroundColor ?? colors.surfaceContainerHigh,
      selectedColor: base.selectedColor ?? colors.primary,
      foregroundColor: base.foregroundColor ?? colors.onSurfaceVariant,
      selectedForegroundColor: base.selectedForegroundColor ?? colors.onPrimary,
      outlineColor: base.outlineColor ?? colors.outlineVariant.withValues(alpha: 0.45),
      scrimColor: base.scrimColor ?? colors.scrim,
      scrimOpacity: base.scrimOpacity ?? (isDark ? 0.6 : 0.3),
      padding: base.padding,
      margin: base.margin,
      itemExtent: base.itemExtent,
      iconSize: base.iconSize,
      labelStyle: base.labelStyle ?? AppTextStyle.labelMedium,
      animationDuration: base.animationDuration,
      animationCurve: base.animationCurve,
      elevation: base.elevation,
      scrimHeight: base.scrimHeight,
      shadowColor: colors.shadow,
    );
  }

  final Color backgroundColor;
  final Color selectedColor;
  final Color foregroundColor;
  final Color selectedForegroundColor;
  final Color outlineColor;
  final Color scrimColor;
  final double scrimOpacity;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double itemExtent;
  final double iconSize;
  final TextStyle labelStyle;
  final Duration animationDuration;
  final Curve animationCurve;
  final double elevation;
  final double scrimHeight;
  final Color shadowColor;
}
