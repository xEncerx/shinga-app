import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A passive badge, action or controlled selection with independent removal.
class SaChip extends StatelessWidget {
  /// Omit [selected] for badges and non-toggle actions.
  const SaChip({
    required this.label,
    this.selected,
    this.negative = false,
    this.tonal = false,
    this.enabled = true,
    this.leadingIcon,
    this.onTap,
    this.onRemove,
    this.removeLabel,
    super.key,
  }) : assert((onRemove == null) == (removeLabel == null), 'Removal requires an accessible label.');

  /// Visible name.
  final String label;

  /// Controlled selection; a selection without an action is disabled.
  final bool? selected;

  /// Marks a selection as an exclusion.
  final bool negative;

  /// Uses a soft rectangular surface for tags rather than an outlined pill.
  final bool tonal;

  /// Disables both actions.
  final bool enabled;

  /// Optional category glyph.
  final SaIconSource? leadingIcon;

  /// Primary action.
  final VoidCallback? onTap;

  /// Optional independent delete action.
  final VoidCallback? onRemove;

  /// Localized, item-specific removal tooltip.
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = selected == true;
    final interactive = onTap != null || selected != null;
    final available = enabled && (!interactive || onTap != null || onRemove != null);
    final foreground = !available
        ? colors.onSurface.withValues(alpha: .38)
        : !active
        ? colors.onSurface
        : negative
        ? colors.onErrorContainer
        : colors.onPrimaryContainer;
    final background = !available
        ? colors.onSurface.withValues(alpha: .12)
        : !active
        ? tonal
              ? colors.surfaceContainerHighest
              : Colors.transparent
        : negative
        ? colors.errorContainer
        : colors.primaryContainer;
    return Material(
      color: background,
      animationDuration: AppMotion.feedback(context),
      shape: tonal
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.r12))
          : StadiumBorder(
              side: BorderSide(color: active ? Colors.transparent : colors.outlineVariant),
            ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Semantics(
              container: true,
              button: interactive,
              selected: selected,
              enabled: interactive ? enabled && onTap != null : null,
              child: InkWell(
                onTap: enabled ? onTap : null,
                focusColor: colors.primary.withValues(alpha: .24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: interactive ? 40 : 32),
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      AppSpacing.s12,
                      AppSpacing.s4,
                      onRemove == null ? AppSpacing.s12 : AppSpacing.s2,
                      AppSpacing.s4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppSpacing.s6,
                      children: [
                        if (active)
                          SaIcon(
                            icon: negative
                                ? const SaIconSource.huge(HugeIconsStrokeRounded.minusSign)
                                : AppIcons.check,
                            size: 16,
                            color: foreground,
                          ),
                        if (leadingIcon case final icon?)
                          SaIcon(icon: icon, size: 16, color: foreground),
                        Flexible(
                          child: SaText(
                            label,
                            style: AppTextStyle.labelMedium.copyWith(color: foreground),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (onRemove != null)
            SaIconButton.standard(
              tooltip: removeLabel,
              icon: AppIcons.close,
              size: SaButtonSize.medium,
              onPressed: enabled ? onRemove : null,
            ),
        ],
      ),
    );
  }
}

/// A collection of chips that handles spacing, wrapping, and expanding automatically.
class SaChipGroup extends StatefulWidget {
  /// Creates a group of custom chips with proper spacing and collapse/expand logic.
  const SaChipGroup({
    required this.chips,
    required this.expandButtonLabel,
    required this.collapseButtonLabel,
    super.key,
    this.spacing = AppSpacing.s8,
    this.runSpacing = AppSpacing.s8,
    this.animationDuration = const Duration(milliseconds: 300),
    this.maxVisibleChips,
  });

  /// The list of chip widgets to display.
  final List<Widget> chips;

  /// The horizontal spacing between chips.
  final double spacing;

  /// The vertical spacing between rows of chips.
  final double runSpacing;

  /// Maximum number of chips to show when collapsed.
  ///
  /// If null, all chips are displayed without the expand/collapse button.
  final int? maxVisibleChips;

  /// The duration of the expand/collapse animation.
  final Duration animationDuration;

  /// Text label for the expand button (e.g., "Show all").
  final String expandButtonLabel;

  /// Text label for the collapse button (e.g., "Hide").
  final String collapseButtonLabel;

  @override
  State<SaChipGroup> createState() => _SaChipGroupState();
}

class _SaChipGroupState extends State<SaChipGroup> {
  bool _isExpanded = false;

  void _toggleExpanded() {
    setState(() {
      _isExpanded = !_isExpanded;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasLimit =
        widget.maxVisibleChips != null && widget.chips.length > widget.maxVisibleChips!;
    final visibleChips = !hasLimit
        ? widget.chips
        : [
            if (_isExpanded) ...widget.chips else ...widget.chips.take(widget.maxVisibleChips!),
          ];

    if (hasLimit) {
      final moreCount = widget.chips.length - widget.maxVisibleChips!;
      visibleChips.add(
        SaChip(
          label: _isExpanded
              ? widget.collapseButtonLabel
              : '${widget.expandButtonLabel} $moreCount',
          leadingIcon: _isExpanded ? AppIcons.collapse : AppIcons.more,
          onTap: _toggleExpanded,
        ),
      );
    }

    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : widget.animationDuration,
      curve: AppMotion.curve,
      alignment: AlignmentDirectional.topStart,
      child: Wrap(
        spacing: widget.spacing,
        runSpacing: widget.runSpacing,
        children: visibleChips,
      ),
    );
  }
}
