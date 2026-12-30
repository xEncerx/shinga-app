import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Live language and visual preferences.
@RoutePage()
class SettingsAppearancePage extends StatelessWidget {
  /// Opens the interface preferences.
  const SettingsAppearancePage({super.key});
  @override
  Widget build(BuildContext context) => SettingsContent(
    title: context.t.settings.appearance.title,
    sliver: const SettingsPreferences(
      child: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s24,
          children: [_Language(), AppearanceThemePicker(), AppearanceTitleButtonStylePicker()],
        ),
      ),
    ),
  );
}

class _Language extends StatelessWidget {
  const _Language();

  static const List<AppLanguage> _options = AppLanguage.values;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final current = context.select<AppSettingsCubit, AppLanguage>(
      (owner) => owner.state.settings.language,
    );
    final title = SaText(t.settings.language.title);
    const icon = SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.internet));
    final owner = context.read<AppSettingsCubit>();
    Future<void> select(AppLanguage language) async {
      if (language != current && !owner.isClosed) await owner.changeLanguage(language);
    }

    if (!SettingsLayout.splitOf(context)) {
      return SaEnumPickerTile(
        value: current,
        values: _options,
        labelBuilder: (value) => value.i18n(t),
        leading: icon,
        title: title,
        dialogTitle: title,
        cancelLabel: t.common.cancel,
        tileColor: context.colors.surfaceContainer,
        constraints: const BoxConstraints(minHeight: 60),
        onChanged: select,
      );
    }
    final menuWidth = (MediaQuery.textScalerOf(context).scale(16) * 18).clamp(288.0, 400.0);

    return MenuAnchor(
      crossAxisUnconstrained: false,
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomEnd,
        fixedSize: WidgetStatePropertyAll(Size.fromWidth(menuWidth)),
      ),
      alignmentOffset: Offset(-menuWidth, 0),
      menuChildren: [
        for (final option in _options)
          MenuItemButton(
            leadingIcon: SizedBox.square(
              dimension: 20,
              child: option == current ? const SaIcon(icon: AppIcons.check) : null,
            ),
            onPressed: () => select(option),
            child: SaText(option.i18n(t)),
          ),
      ],
      builder: (context, controller, _) => SaListTile.standalone(
        leading: icon,
        title: Row(
          spacing: AppSpacing.s8,
          children: [
            Expanded(child: title),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SaText(
                  current.i18n(t),
                  style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
            ),
          ],
        ),
        trailing: const SaIcon(icon: AppIcons.expand),
        constraints: const BoxConstraints(minHeight: 58),
        onTap: controller.isOpen ? controller.close : controller.open,
      ),
    );
  }
}
