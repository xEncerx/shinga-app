import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that displays a selectable list of color schemes.
class ColorSchemeSelector extends StatelessWidget {
  /// Creates a [ColorSchemeSelector] widget.
  const ColorSchemeSelector({
    required this.currentScheme,
    super.key,
  });

  /// The currently selected color scheme.
  final AppColorScheme currentScheme;

  @override
  Widget build(BuildContext context) {
    return BlocSelector<AppSettingsCubit, AppSettingsState, AppThemeMode>(
      selector: (state) => state.settings.themeMode,
      builder: (_, themeMode) => Wrap(
        runSpacing: AppSpacing.s,
        spacing: AppSpacing.s,
        children: AppColorScheme.values.map((scheme) {
          final isSelected = scheme == currentScheme;
          final primaryColor = Theme.of(context).effectivePrimaryColor(scheme.toColorScheme());
          final labels = Translations.of(context).settings.appearance.colorScheme;
          final label = switch (scheme) {
            AppColorScheme.shadBlue => labels.blue,
            AppColorScheme.shadGreen => labels.green,
            AppColorScheme.shadNeutral => labels.neutral,
            AppColorScheme.shadOrange => labels.orange,
            AppColorScheme.shadRed => labels.red,
            AppColorScheme.shadRose => labels.rose,
            AppColorScheme.shadViolet => labels.violet,
            AppColorScheme.shadYellow => labels.yellow,
          };

          return Semantics(
            label: label,
            selected: isSelected,
            button: true,
            child: InkWell(
              mouseCursor: SystemMouseCursors.click,
              borderRadius: BorderRadius.circular(AppRadius.m),
              onTap: () => context.read<AppSettingsCubit>().changeColorScheme(scheme),
              child: SizedBox(
                width: 40,
                height: 40,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(AppSpacing.spaceUnit * 0.375),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.m),
                    border: Border.all(
                      color: isSelected ? primaryColor : Colors.transparent,
                      width: isSelected ? 2 : 0,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: primaryColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
