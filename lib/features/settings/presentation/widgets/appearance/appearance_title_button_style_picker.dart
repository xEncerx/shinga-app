import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selects how results and library titles are rendered.
class AppearanceTitleButtonStylePicker extends StatelessWidget {
  /// Creates the layout previews.
  const AppearanceTitleButtonStylePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final current = context.select<AppSettingsCubit, TitleButtonStyle>(
      (owner) => owner.state.settings.titleButtonStyle,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s12,
      children: [
        SettingsHeading(t.settings.appearance.titleButtonStyle.title),
        SaChoiceCards(
          value: current,
          onChanged: context.read<AppSettingsCubit>().changeTitleButtonStyle,
          choices: [
            for (final layout in [TitleButtonStyle.tile, TitleButtonStyle.card])
              (
                value: layout,
                label: layout.i18n(t),
                preview: CustomPaint(
                  size: const Size(128, 68),
                  painter: _TitlePreview(
                    layout,
                    layout == current ? context.colors.primary : context.colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TitlePreview extends CustomPainter {
  const _TitlePreview(this.layout, this.color);

  final TitleButtonStyle layout;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    canvas
      ..save()
      ..scale(size.width / 128, size.height / 68);
    void block(double x, double y, double width, double height, double opacity) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, width, height),
        const Radius.circular(AppRadius.r4),
      ),
      paint..color = color.withValues(alpha: opacity),
    );
    for (var i = 0; i < 3; i++) {
      switch (layout) {
        case TitleButtonStyle.card:
          final x = i * 45.0;
          block(x, 4, 38, 51, .3 + .15 * i);
          block(x, 60, 30, 5, .75);
        case TitleButtonStyle.tile:
          final y = i * 24.0;
          block(0, y, 17, 20, .4);
          block(24, y + 3, i == 1 ? 70 : 94, 5, .75);
          block(24, y + 12, 50, 4, .35);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TitlePreview old) => old.layout != layout || old.color != color;
}
