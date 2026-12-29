import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that allows selecting the application theme and color scheme.
class AppearanceThemePicker extends StatelessWidget {
  /// Creates an [AppearanceThemePicker] widget.
  const AppearanceThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaCard(
      child: SaSection(
        title: SaText(t.settings.appearance.themeTitle),
        icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.paintBoard)),
        child: BlocSelector<AppSettingsCubit, AppSettingsState, (AppThemeMode, AppColorScheme)>(
          selector: (state) => (state.settings.themeMode, state.settings.colorScheme),
          builder: (_, themeData) => Column(
            spacing: AppSpacing.s16,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                color: context.colors.surfaceContainerHighest,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s4),
                  child: LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedAlign(
                              alignment: AlignmentDirectional(
                                -1 +
                                    2 *
                                        AppThemeMode.values.indexOf(themeData.$1) /
                                        (AppThemeMode.values.length - 1),
                                0,
                              ),
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 250),
                              curve: Curves.easeInOutCubic,
                              child: FractionallySizedBox(
                                widthFactor: 1 / AppThemeMode.values.length,
                                heightFactor: 1,
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: context.colors.primary,
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SegmentedButton<AppThemeMode>(
                          showSelectedIcon: false,
                          expandedInsets: EdgeInsets.zero,
                          style: SegmentedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            selectedBackgroundColor: Colors.transparent,
                            overlayColor: Colors.transparent,
                            splashFactory: NoSplash.splashFactory,
                            side: BorderSide.none,
                            shape: const StadiumBorder(),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.standard,
                          ),
                          segments: [
                            for (final mode in AppThemeMode.values)
                              ButtonSegment(
                                value: mode,
                                label: SizedBox(
                                  width: constraints.maxWidth / AppThemeMode.values.length,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.s8,
                                      vertical: AppSpacing.s12,
                                    ),
                                    child: SaText(
                                      mode.i18n,
                                      textAlign: TextAlign.center,
                                      style: AppTextStyle.labelMedium.copyWith(
                                        color: mode == themeData.$1
                                            ? context.colors.onPrimary
                                            : context.colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                          selected: {themeData.$1},
                          onSelectionChanged: (mode) =>
                              context.read<AppSettingsCubit>().changeThemeMode(mode.first),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SaText(
                t.settings.appearance.colorScheme.title,
                style: AppTextStyle.labelMedium,
              ),
              ColorSchemeSelector(currentScheme: themeData.$2),
            ],
          ),
        ),
      ),
    );
  }
}
