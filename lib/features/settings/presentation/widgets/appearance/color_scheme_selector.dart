import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selectable accent samples with a ring and check for the current palette.
class ColorSchemeSelector extends StatelessWidget {
  /// Creates the palette options.
  const ColorSchemeSelector({required this.currentScheme, super.key});

  /// Current application palette.
  final AppColorScheme currentScheme;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final theme = Theme.of(context);
    final duration = AppMotion.feedback(context);
    
    return Wrap(
      spacing: AppSpacing.s4,
      runSpacing: AppSpacing.s4,
      children: AppColorScheme.values.map((scheme) {
        final selected = scheme == currentScheme;
        final color = theme.effectivePrimaryColor(scheme.toColorScheme());
        final label = scheme.i18n(t);
        return Semantics(
          label: label,
          selected: selected,
          button: true,
          inMutuallyExclusiveGroup: true,
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => context.read<AppSettingsCubit>().changeColorScheme(scheme),
              child: SizedBox.square(
                dimension: 48,
                child: Center(
                  child: AnimatedContainer(
                    duration: duration,
                    curve: AppMotion.curve,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: selected ? 2 : 0,
                        color: selected ? color : color.withValues(alpha: 0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.s4),
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                        child: SizedBox.square(
                          dimension: 32,
                          child: selected
                              ? Center(
                                  child: SaIcon(
                                    icon: AppIcons.check,
                                    color: context.colors.onPrimary,
                                    size: 20,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
