import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/dialogs/plugin_setting_description_dialog.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/setting_draft.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Field name and independent help, unaffected by edit state.
final class PluginSettingHeader extends StatelessWidget {
  /// Presents the required marker alongside its accessible label.
  const PluginSettingHeader({required this.draft, super.key});

  /// Local field state.
  final SettingDraft draft;

  @override
  Widget build(BuildContext context) {
    final definition = draft.definition;
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final label = definition.label.resolveLocale(t);
    final description = definition.description?.resolveLocale(t);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          label: definition.required ? '$label, ${s.required}' : label,
          excludeSemantics: true,
          child: SaText(
            definition.required ? '$label *' : label,
            style: AppTextStyle.titleSmall,
          ),
        ),
        if (description != null)
          SaIconButton.standard(
            tooltip: s.help(label: label),
            icon: AppIcons.info,
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  PluginSettingDescriptionDialog(title: label, description: description),
            ),
          ),
      ],
    );
  }
}

/// Stable trailing target, independent of title and subtitle baselines.
final class PluginSettingMenu extends StatelessWidget {
  /// Reserves only the trailing target when no contextual action is available.
  const PluginSettingMenu({required this.draft, required this.enabled, super.key});

  /// Local field state.
  final SettingDraft draft;

  /// Blocks mutations during host operations.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final label = draft.definition.label.resolveLocale(t);
    return SizedBox.square(
      dimension: 44,
      child: !draft.canReset && !draft.canUndo
          ? null
          : PopupMenuButton<VoidCallback>(
              enabled: enabled,
              tooltip: '${s.more}: $label',
              borderRadius: BorderRadius.circular(AppRadius.full),
              onSelected: (action) {
                if (context.mounted && enabled) action();
              },
              itemBuilder: (_) => [
                if (draft.canUndo) PopupMenuItem(value: draft.undo, child: SaText(s.undo)),
                if (draft.canReset)
                  PopupMenuItem(
                    value: draft.reset,
                    child: SaText(draft.hasDefault ? s.reset : t.common.clear),
                  ),
              ],
              child: const Center(child: SaIcon(icon: AppIcons.more)),
            ),
    );
  }
}
