import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';
import 'package:ui_kit_catalog/sample_data.dart';
import 'package:ui_kit_catalog/samples.dart';

/// Foreground and background pairs for the selected theme.
const Widget colorsPage = _Colors();

/// Editable specimens for each typography role.
const Widget typographyPage = _Typography();

/// Spacing tokens shown at their actual widths.
const Widget spacingPage = _Spacing();

/// Radius scale and decorative motifs.
const Widget shapesPage = _Shapes();

/// Icon sizes, glyphs and decoration.
const Widget iconsPage = _Icons();

class _Colors extends StatelessWidget {
  const _Colors();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final a = context.appColors;
    return SampleStack([
      _Swatches('Accent pairs', [
        ('Primary', c.primary, c.onPrimary),
        ('Primary container', c.primaryContainer, c.onPrimaryContainer),
        ('Secondary', c.secondary, c.onSecondary),
        ('Secondary container', c.secondaryContainer, c.onSecondaryContainer),
        ('Tertiary', c.tertiary, c.onTertiary),
        ('Tertiary container', c.tertiaryContainer, c.onTertiaryContainer),
      ]),
      _Swatches('Feedback', [
        ('Success', a.success, a.onSuccess),
        ('Success container', a.successContainer, a.onSuccessContainer),
        ('Warning', a.warning, a.onWarning),
        ('Warning container', a.warningContainer, a.onWarningContainer),
        ('Error', c.error, c.onError),
        ('Error container', c.errorContainer, c.onErrorContainer),
      ]),
      _Swatches('Surfaces', [
        ('Surface', c.surface, c.onSurface),
        ('Inverse', c.inverseSurface, c.onInverseSurface),
        ('Lowest', c.surfaceContainerLowest, c.onSurface),
        ('Low', c.surfaceContainerLow, c.onSurface),
        ('Container', c.surfaceContainer, c.onSurface),
        ('High', c.surfaceContainerHigh, c.onSurface),
        ('Highest', c.surfaceContainerHighest, c.onSurface),
      ]),
    ]);
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches(this.title, this.colors);

  final String title;
  final List<(String, Color, Color)> colors;

  @override
  Widget build(BuildContext context) => SaSection(
    title: SaText(title),
    child: LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= AppBreakpoints.desktop
            ? 4
            : box.maxWidth >= 400
            ? 2
            : 1;
        final width = (box.maxWidth - (columns - 1) * AppSpacing.s8) / columns;
        return Wrap(
          spacing: AppSpacing.s8,
          runSpacing: AppSpacing.s8,
          children: [
            for (final (name, fill, ink) in colors)
              SizedBox(
                width: width,
                child: SaCard(
                  color: fill,
                  child: SampleStack([
                    SaText(name, style: AppTextStyle.labelLarge.copyWith(color: ink)),
                    SaText(argbLabel(fill), style: AppTextStyle.bodySmall.copyWith(color: ink)),
                  ], gap: AppSpacing.s8),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _Typography extends StatefulWidget {
  const _Typography();

  @override
  State<_Typography> createState() => _TypographyState();
}

class _TypographyState extends State<_Typography> {
  bool _bold = false;
  String _text = '';

  static const Map<String, TextStyle> _styles = {
    'Display L': AppTextStyle.displayLarge,
    'Display M': AppTextStyle.displayMedium,
    'Display S': AppTextStyle.displaySmall,
    'Headline L': AppTextStyle.headlineLarge,
    'Headline M': AppTextStyle.headlineMedium,
    'Headline S': AppTextStyle.headlineSmall,
    'Title L': AppTextStyle.titleLarge,
    'Title M': AppTextStyle.titleMedium,
    'Title S': AppTextStyle.titleSmall,
    'Body L': AppTextStyle.bodyLarge,
    'Body M': AppTextStyle.bodyMedium,
    'Body S': AppTextStyle.bodySmall,
    'Label L': AppTextStyle.labelLarge,
    'Label M': AppTextStyle.labelMedium,
    'Label S': AppTextStyle.labelSmall,
  };

  @override
  Widget build(BuildContext context) => SampleStack([
    Sample(
      'Nunito',
      SampleStack([
        SaTextField(
          labelText: 'Specimen',
          hintText: 'Quiet skies',
          onChanged: (text) => setState(() => _text = text),
        ),
        SampleToggle('Emphasized', _bold, (value) => setState(() => _bold = value)),
      ], gap: AppSpacing.s8),
    ),
    for (final entry in _styles.entries)
      SampleStack([
        SaText(
          '${entry.key} · ${entry.value.fontSize} px',
          style: AppTextStyle.labelMedium.copyWith(color: context.colors.primary),
        ),
        SaText(
          _text.isEmpty ? 'Quiet skies' : _text,
          style: _bold ? entry.value.emphasized : entry.value,
        ),
      ], gap: AppSpacing.s4),
  ]);
}

class _Spacing extends StatelessWidget {
  const _Spacing();

  @override
  Widget build(BuildContext context) => Sample(
    'Spacing scale',
    SampleStack([
      for (final gap in const [
        AppSpacing.s1,
        AppSpacing.s2,
        AppSpacing.s4,
        AppSpacing.s6,
        AppSpacing.s8,
        AppSpacing.s12,
        AppSpacing.s16,
        AppSpacing.s20,
        AppSpacing.s24,
        AppSpacing.s32,
        AppSpacing.s40,
        AppSpacing.s48,
        AppSpacing.s64,
      ])
        Row(
          spacing: AppSpacing.s16,
          children: [
            SizedBox(width: 72, child: SaText('s${gap.toInt()}', style: AppTextStyle.labelLarge)),
            Container(width: gap, height: 24, color: context.colors.primary),
          ],
        ),
    ], gap: AppSpacing.s12),
  );
}

class _Shapes extends StatelessWidget {
  const _Shapes();

  @override
  Widget build(BuildContext context) => SampleStack([
    Sample(
      'Corner radius',
      SampleRow([
        for (final radius in const [
          AppRadius.r2,
          AppRadius.r4,
          AppRadius.r8,
          AppRadius.r12,
          AppRadius.r16,
          AppRadius.r20,
          AppRadius.r24,
          AppRadius.r28,
          AppRadius.r32,
          AppRadius.full,
        ])
          Container(
            alignment: Alignment.center,
            width: 100,
            height: 80,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color: context.colors.primaryContainer,
            ),
            child: SaText(
              radius == AppRadius.full ? 'Full' : 'r${radius.toInt()}',
              style: AppTextStyle.labelLarge.copyWith(color: context.colors.onPrimaryContainer),
            ),
          ),
      ]),
    ),
    Sample(
      'Motifs',
      SampleRow([
        const SaMotif(child: SaIcon(icon: AppIcons.book)),
        SaMotif(
          shape: MaterialShapeBorder(shape: MaterialShapes.sunny),
          child: const SaIcon(icon: AppIcons.home),
        ),
        const SaMotif(
          shape: CircleBorder(),
          child: SaIcon(icon: AppIcons.plugins),
        ),
      ]),
    ),
  ]);
}

class _Icons extends StatefulWidget {
  const _Icons();

  @override
  State<_Icons> createState() => _IconsState();
}

class _IconsState extends State<_Icons> {
  int _size = 24;

  static const Map<String, SaIconSource> _icons = {
    'Add': AppIcons.add,
    'Edit': AppIcons.edit,
    'Delete': AppIcons.delete,
    'Close': AppIcons.close,
    'Back': AppIcons.back,
    'Forward': AppIcons.forward,
    'Search': AppIcons.search,
    'Settings': AppIcons.settings,
    'More': AppIcons.more,
    'Copy': AppIcons.copy,
    'Share': AppIcons.share,
    'Check': AppIcons.check,
    'Success': AppIcons.success,
    'Warning': AppIcons.warning,
    'Error': AppIcons.error,
    'Info': AppIcons.info,
    'Expand': AppIcons.expand,
    'Collapse': AppIcons.collapse,
    'Plugins': AppIcons.plugins,
    'Book': AppIcons.book,
    'Home': AppIcons.home,
  };

  @override
  Widget build(BuildContext context) => SampleStack([
    SampleChoice(
      'Icon size',
      const {16: '16 px', 20: '20 px', 24: '24 px', 32: '32 px', 48: '48 px'},
      _size,
      (value) => setState(() => _size = value),
    ),
    Sample(
      'Stroke rounded',
      SampleRow([
        for (final entry in _icons.entries)
          SizedBox(
            width: 112,
            child: SampleStack([
              Center(
                child: SaIcon(icon: entry.value, size: _size.toDouble()),
              ),
              SaText(entry.key, textAlign: TextAlign.center, style: AppTextStyle.labelMedium),
            ], gap: AppSpacing.s8),
          ),
      ]),
    ),
    const Sample(
      'Decoration & alignment',
      SampleRow([
        SaDecoratedIcon(icon: AppIcons.home),
        SaDecoratedIcon(icon: AppIcons.info, shape: BoxShape.circle),
        SaText.icon('Book', icon: AppIcons.book),
        SaIconText(
          label: SaText('Next'),
          icon: SaIcon(icon: AppIcons.forward),
          iconAlignment: SaIconAlignment.end,
        ),
      ]),
    ),
  ]);
}
