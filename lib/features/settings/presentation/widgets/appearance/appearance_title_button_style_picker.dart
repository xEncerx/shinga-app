import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that allows selecting the title display style.
class AppearanceTitleButtonStylePicker extends StatelessWidget {
  /// Creates an [AppearanceTitleButtonStylePicker] widget.
  const AppearanceTitleButtonStylePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaCard(
      child: SaSection(
        title: SaText(t.settings.appearance.titleButtonStyle.title),
        icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.gridView)),
        child: BlocSelector<AppSettingsCubit, AppSettingsState, TitleButtonStyle>(
          selector: (state) => state.settings.titleButtonStyle,
          builder: (context, titleButtonStyle) {
            return Row(
              spacing: AppSpacing.s16,
              children: [
                _TitleButtonStyleOption(
                  label: t.settings.appearance.titleButtonStyle.list,
                  isSelected: titleButtonStyle == TitleButtonStyle.tile,
                  onTap: () => context.read<AppSettingsCubit>().changeTitleButtonStyle(
                    TitleButtonStyle.tile,
                  ),
                  child: const _ListPreview(),
                ),
                _TitleButtonStyleOption(
                  label: t.settings.appearance.titleButtonStyle.grid,
                  isSelected: titleButtonStyle == TitleButtonStyle.card,
                  onTap: () => context.read<AppSettingsCubit>().changeTitleButtonStyle(
                    TitleButtonStyle.card,
                  ),
                  child: const _GridPreview(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TitleButtonStyleOption extends StatelessWidget {
  const _TitleButtonStyleOption({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: label,
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(AppRadius.r16),
        child: Container(
          width: 80,
          height: 110,
          padding: const EdgeInsets.all(AppSpacing.s4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.r16),
            border: Border.all(
              color: isSelected ? colors.primary : colors.outline,
              width: 2.5,
            ),
            color: isSelected ? colors.secondaryContainer : colors.surfaceContainerHighest,
          ),
          child: Stack(
            children: [
              child,
              if (isSelected)
                Align(
                  alignment: Alignment.bottomRight,
                  child: SaIcon(
                    icon: AppIcons.success,
                    size: 18,
                    color: colors.primary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListPreview extends StatelessWidget {
  const _ListPreview();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      itemCount: 4,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s8),
      padding: const EdgeInsets.all(AppSpacing.s4),
      itemBuilder: (_, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.onSurfaceVariant.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(AppRadius.full),
        ),
        child: const SizedBox(height: 8),
      ),
    );
  }
}

class _GridPreview extends StatelessWidget {
  const _GridPreview();

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: AppSpacing.s8,
      crossAxisSpacing: AppSpacing.s8,
      padding: const EdgeInsets.all(AppSpacing.s8).copyWith(top: AppSpacing.s4),
      childAspectRatio: 3 / 4,
      children: List.generate(
        4,
        (_) => DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.onSurfaceVariant.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(AppRadius.r4),
          ),
        ),
      ),
    );
  }
}
