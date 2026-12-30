import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Mode previews use the active accent, including during theme transitions.
class AppearanceThemePicker extends StatelessWidget {
  /// Creates the theme and palette choices.
  const AppearanceThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final appearanceT = t.settings.appearance;
    final (mode, scheme) = context.select<AppSettingsCubit, (AppThemeMode, AppColorScheme)>(
      (owner) => (owner.state.settings.themeMode, owner.state.settings.colorScheme),
    );
    final colors = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s12,
      children: [
        SettingsHeading(appearanceT.themeTitle),
        SaChoiceCards(
          value: mode,
          onChanged: context.read<AppSettingsCubit>().changeThemeMode,
          choices: [
            for (final option in AppThemeMode.values)
              (
                value: option,
                label: option.i18n(t),
                preview: CustomPaint(
                  size: const Size(138, 68),
                  painter: _ThemePreview(
                    option,
                    colors.primary,
                    dark ? colors.onSurface : colors.surface,
                    dark ? colors.surface : colors.onSurface,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox.shrink(),
        SettingsHeading(appearanceT.colorScheme.title),
        ColorSchemeSelector(currentScheme: scheme),
      ],
    );
  }
}

class _ThemePreview extends CustomPainter {
  const _ThemePreview(this.mode, this.accent, this.light, this.dark);

  final AppThemeMode mode;
  final Color accent;
  final Color light;
  final Color dark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    final width = size.width;
    void layer(Color surface, Color ink) {
      canvas.drawPaint(paint..color = surface);
      void block(Rect rect, Color color) => canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(AppRadius.r4)),
        paint..color = color,
      );
      block(Rect.fromLTWH(width * .08, 9, width * .42, 6), ink.withValues(alpha: .7));
      for (var i = 0; i < 3; i++) {
        block(
          Rect.fromLTWH(width * (.08 + i * .29), 23, width * .25, 36),
          i == 0 ? accent : ink.withValues(alpha: i == 1 ? .2 : .35),
        );
      }
    }

    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AppRadius.r12)),
      );
    if (mode != AppThemeMode.dark) layer(light, dark);
    if (mode == AppThemeMode.system) {
      canvas.clipPath(
        Path()
          ..moveTo(width, 0)
          ..lineTo(width, size.height)
          ..lineTo(0, size.height)
          ..close(),
      );
    }
    if (mode != AppThemeMode.light) layer(dark, light);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThemePreview old) =>
      old.mode != mode || old.accent != accent || old.light != light || old.dark != dark;
}
