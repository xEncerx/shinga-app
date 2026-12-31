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
    return Wrap(
      spacing: AppSpacing.s4,
      runSpacing: AppSpacing.s4,
      children: [
        for (final scheme in AppColorScheme.values)
          SaColorSwatch(
            selected: scheme == currentScheme,
            color: theme.effectivePrimaryColor(scheme.toColorScheme()),
            label: scheme.i18n(t),
            onTap: () => context.read<AppSettingsCubit>().changeColorScheme(scheme),
          ),
      ],
    );
  }
}
