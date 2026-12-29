import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Coordinated Material size variants.
enum SaButtonSize {
  /// Inline actions in compact rows.
  xSmall(
    ButtonSizeVariant.xSmall,
    AppTextStyle.labelSmall,
    30,
    16,
    18,
    AppSpacing.s12,
    AppSpacing.s4,
  ),

  /// Ordinary secondary controls.
  small(
    ButtonSizeVariant.small,
    AppTextStyle.labelMedium,
    36,
    18,
    22,
    AppSpacing.s16,
    AppSpacing.s6,
  ),

  /// Standard standalone actions.
  medium(
    ButtonSizeVariant.medium,
    AppTextStyle.labelLarge,
    42,
    20,
    24,
    AppSpacing.s20,
    AppSpacing.s8,
  ),

  /// Prominent actions.
  large(
    ButtonSizeVariant.large,
    AppTextStyle.titleMedium,
    52,
    24,
    28,
    AppSpacing.s24,
    AppSpacing.s8,
  ),

  /// Focal actions in a dedicated workspace.
  xLarge(
    ButtonSizeVariant.xLarge,
    AppTextStyle.titleLarge,
    64,
    28,
    32,
    AppSpacing.s32,
    AppSpacing.s12,
  );

  SaButtonSize(
    this._material,
    this._label,
    this._extent,
    this._icon,
    this._standaloneIcon,
    this._inset,
    this._gap,
  );

  final ButtonSizeVariant _material;
  final TextStyle _label;
  final double _extent;
  final double _icon;
  final double _standaloneIcon;
  final double _inset;
  final double _gap;
}

/// Semantic intent independent of the action's hierarchy.
enum SaButtonTone {
  /// Ordinary action.
  normal,

  /// Potentially destructive action.
  destructive,
}

enum _Variant { filled, tonal, outlined, text }

/// Labelled action with optional icon and stable progress geometry.
class SaButton extends StatelessWidget {
  /// A filled action.
  const SaButton.filled({
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconAlignment = SaIconAlignment.start,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.filled;

  /// A tonal action.
  const SaButton.tonal({
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconAlignment = SaIconAlignment.start,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.tonal;

  /// A outlined action.
  const SaButton.outlined({
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconAlignment = SaIconAlignment.start,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.outlined;

  /// A text action.
  const SaButton.text({
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconAlignment = SaIconAlignment.start,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.text;

  /// Label styled by the control.
  final Widget label;

  /// Optional action glyph.
  final SaIconSource? icon;

  /// Location of the glyph relative to the label.
  final SaIconAlignment iconAlignment;

  /// Fires once on activation. Null disables activation.
  final VoidCallback? onPressed;

  /// Optional secondary gesture.
  final VoidCallback? onLongPress;

  /// Preserve dimensions and semantics while blocking activation.
  final bool isLoading;

  /// Coordinated control metrics.
  final SaButtonSize size;

  /// Intent independent of prominence.
  final SaButtonTone tone;

  /// Explicit presentation overrides for exceptional contexts.
  final ButtonStyle? style;

  /// Borrowed focus handle.
  final FocusNode? focusNode;

  /// Requests initial focus.
  final bool autofocus;
  final _Variant _variant;

  @override
  Widget build(BuildContext context) {
    final create = switch (_variant) {
      _Variant.filled => FilledButton.new,
      _Variant.tonal => FilledButton.tonal,
      _Variant.text => TextButton.new,
      _Variant.outlined => OutlinedButton.new,
    };
    final content = icon == null
        ? label
        : SaIconText(
            label: label,
            icon: SaIcon(icon: icon!),
            iconAlignment: iconAlignment,
            spacing: size._gap,
          );

    return create(
      onPressed: isLoading ? null : onPressed,
      onLongPress: isLoading ? null : onLongPress,
      focusNode: focusNode,
      autofocus: autofocus,
      style: _actionStyle(context, _variant, tone, size, style),
      child: _BusyContent(busy: isLoading, child: content),
    );
  }
}

/// Compact action using the same semantic tones as [SaButton].
class SaIconButton extends StatelessWidget {
  /// A filled icon action.
  const SaIconButton.filled({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.isSelected,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.filled;

  /// A tonal icon action.
  const SaIconButton.tonal({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.isSelected,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.tonal;

  /// A outlined icon action.
  const SaIconButton.outlined({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.isSelected,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.outlined;

  /// A standard icon action.
  const SaIconButton.standard({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.isSelected,
    this.onLongPress,
    this.isLoading = false,
    this.size = SaButtonSize.small,
    this.tone = SaButtonTone.normal,
    this.style,
    this.focusNode,
    this.autofocus = false,
    super.key,
  }) : _variant = _Variant.text;

  /// Action glyph.
  final SaIconSource icon;

  /// Localized description for this symbol.
  final String? tooltip;

  /// Toggle state, or null for a momentary action.
  final bool? isSelected;

  /// Fires once on activation. Null disables activation.
  final VoidCallback? onPressed;

  /// Optional secondary gesture.
  final VoidCallback? onLongPress;

  /// Preserve dimensions and semantics while blocking activation.
  final bool isLoading;

  /// Coordinated control metrics.
  final SaButtonSize size;

  /// Intent independent of prominence.
  final SaButtonTone tone;

  /// Explicit presentation overrides for exceptional contexts.
  final ButtonStyle? style;

  /// Borrowed focus handle.
  final FocusNode? focusNode;

  /// Requests initial focus.
  final bool autofocus;
  final _Variant _variant;

  @override
  Widget build(BuildContext context) {
    final create = switch (_variant) {
      _Variant.filled => IconButton.filled,
      _Variant.tonal => IconButton.filledTonal,
      _Variant.text => IconButton.new,
      _Variant.outlined => IconButton.outlined,
    };

    return create(
      onPressed: isLoading ? null : onPressed,
      onLongPress: isLoading ? null : onLongPress,
      focusNode: focusNode,
      autofocus: autofocus,
      isSelected: isSelected,
      tooltip: tooltip,
      style: _actionStyle(context, _variant, tone, size, style, iconOnly: true),
      icon: _BusyContent(
        busy: isLoading,
        child: SaIcon(icon: icon),
      ),
    );
  }
}

ButtonStyle _actionStyle(
  BuildContext context,
  _Variant variant,
  SaButtonTone tone,
  SaButtonSize size,
  ButtonStyle? override, {
  bool iconOnly = false,
}) {
  final group = context.dependOnInheritedWidgetOfExactType<_Join>();
  final colors = context.colors;
  final danger = tone == SaButtonTone.destructive;
  final (Color? fill, Color ink) = switch (variant) {
    _Variant.filled => (colors.error, colors.onError),
    _Variant.tonal => (colors.errorContainer, colors.onErrorContainer),
    _ => (null, colors.error),
  };
  WidgetStateProperty<Color?>? enabled(Color? value) => danger && value != null
      ? WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? null : value,
        )
      : null;

  final base = ButtonStyle(
    sizeVariant: size._material,
    minimumSize: WidgetStatePropertyAll(Size.square(size._extent)),
    iconSize: WidgetStatePropertyAll(iconOnly ? size._standaloneIcon : size._icon),
    padding: WidgetStatePropertyAll(
      iconOnly
          ? EdgeInsets.zero
          : EdgeInsets.symmetric(horizontal: size._inset, vertical: AppSpacing.s4),
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: WidgetStatePropertyAll(size._label),
    animationDuration: AppMotion.feedback(context),
    backgroundColor: enabled(fill),
    foregroundColor: enabled(ink),
    iconColor: enabled(ink),
    shape: group == null
        ? null
        : WidgetStateProperty.resolveWith(
            (states) => group.shape(states.contains(WidgetState.pressed)),
          ),
  );

  return override?.merge(base) ?? base;
}

class _BusyContent extends StatelessWidget {
  const _BusyContent({required this.busy, required this.child});

  final bool busy;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      Opacity(
        opacity: busy ? 0 : 1,
        alwaysIncludeSemantics: true,
        child: child,
      ),
      if (busy)
        const Positioned.fill(
          child: ExcludeSemantics(child: Center(child: SaLoadingIndicator(size: 20))),
        ),
    ],
  );
}

/// Related independent actions. The group stacks when labels no longer fit.
class SaButtonGroup extends StatelessWidget {
  /// Separate pill actions.
  const SaButtonGroup({required this.children, super.key}) : _connected = false;

  /// Joined actions with tight inner corners.
  const SaButtonGroup.connected({required this.children, super.key}) : _connected = true;

  /// Labelled or icon actions in reading order.
  final List<Widget> children;
  final bool _connected;

  @override
  Widget build(BuildContext context) {
    final separate = OverflowBar(
      spacing: AppSpacing.s8,
      overflowSpacing: AppSpacing.s4,
      overflowAlignment: OverflowBarAlignment.center,
      children: children,
    );
    if (!_connected || children.length < 2) return separate;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Allow room for the label to wrap without forcing an icon off screen.
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final minimum = children.fold<double>(AppSpacing.s2 * (children.length - 1), (
          width,
          child,
        ) {
          return width +
              switch (child) {
                SaIconButton(:final size) => size._extent,
                SaButton(:final size, :final icon) =>
                  2 * size._inset + 64 * scale + (icon == null ? 0 : size._icon + size._gap),
                _ => 96 * scale,
              };
        });
        if (constraints.maxWidth < minimum) return separate;
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.s2,
          children: [
            for (var i = 0; i < children.length; i++)
              if (children[i] is SaIconButton)
                _Join(first: i == 0, last: i == children.length - 1, child: children[i])
              else
                Flexible(
                  child: _Join(first: i == 0, last: i == children.length - 1, child: children[i]),
                ),
          ],
        );
      },
    );
  }
}

class _Join extends InheritedWidget {
  const _Join({required this.first, required this.last, required super.child});

  final bool first;
  final bool last;

  RoundedRectangleBorder shape(bool pressed) {
    final outer = Radius.circular(pressed ? AppRadius.r16 : AppRadius.full);
    final inner = Radius.circular(pressed ? AppRadius.r12 : AppRadius.r4);
    return RoundedRectangleBorder(
      borderRadius: BorderRadiusDirectional.horizontal(
        start: first ? outer : inner,
        end: last ? outer : inner,
      ),
    );
  }

  @override
  bool updateShouldNotify(_Join oldWidget) => oldWidget.first != first || oldWidget.last != last;
}
