import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/dialogs/plugin_setting_description_dialog.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Gives each setting a consistent label and keyboard-accessible help action.
final class PluginSettingHeader extends StatelessWidget {
  /// Creates a header from one manifest declaration.
  const PluginSettingHeader({required this.definition, super.key});

  /// Declaration whose localized text is shown.
  final PluginSettingDefinition definition;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final label = definition.label.resolveLocale(t);
    final description = definition.description?.resolveLocale(t);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.s,
        children: [
          Flexible(child: SaText(label, style: AppTextStyle.titleM)),
          if (description != null)
            const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.info), size: 18),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (description == null)
          content
        else
          SaTextButton(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
            foregroundColor: context.colors.onSurface,
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  PluginSettingDescriptionDialog(title: label, description: description),
            ),
            child: content,
          ),
        if (definition.required)
          SaText(
            t.plugins.settings.required,
            style: AppTextStyle.captionL.copyWith(color: context.colors.onSurfaceVariant),
          ),
      ],
    );
  }
}
