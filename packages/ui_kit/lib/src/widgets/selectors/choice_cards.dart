import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A short single-choice group with decorative previews and wrapping labels.
class SaChoiceCards<T> extends StatelessWidget {
  /// Values must be distinct. The label names the entire selectable card.
  const SaChoiceCards({
    required this.value,
    required this.choices,
    required this.onChanged,
    super.key,
  });

  /// Selected value.
  final T value;

  /// Ordered options, each with a non-interactive preview.
  final List<({T value, String label, Widget preview})> choices;

  /// Called when a different option is activated.
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = AppSpacing.s8;
      final minWidth = MediaQuery.textScalerOf(context).scale(94);
      final columns = math.max(
        1,
        math.min(choices.length, ((constraints.maxWidth + gap) / (minWidth + gap)).floor()),
      );
      final width = math.min<double>(200, (constraints.maxWidth - gap * (columns - 1)) / columns);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final choice in choices)
            SizedBox(
              width: width,
              child: _Card(
                label: choice.label,
                selected: choice.value == value,
                onTap: () {
                  if (choice.value != value) onChanged(choice.value);
                },
                child: choice.preview,
              ),
            ),
        ],
      );
    },
  );
}

class _Card extends StatelessWidget {
  const _Card({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? colors.primaryContainer : colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.r20),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s8,
                  vertical: AppSpacing.s12,
                ),
                child: Column(
                  spacing: AppSpacing.s8,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 68,
                      child: ExcludeSemantics(
                        child: IgnorePointer(
                          child: IconTheme.merge(
                            data: IconThemeData(size: 32, color: foreground),
                            child: Center(child: child),
                          ),
                        ),
                      ),
                    ),
                    SaText(
                      label,
                      textAlign: TextAlign.center,
                      style: AppTextStyle.labelLarge.copyWith(color: foreground),
                    ),
                  ],
                ),
              ),
              if (selected)
                PositionedDirectional(
                  top: AppSpacing.s8,
                  end: AppSpacing.s8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: colors.primary),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.s2),
                      child: SaIcon(icon: AppIcons.check, size: 16, color: colors.onPrimary),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
