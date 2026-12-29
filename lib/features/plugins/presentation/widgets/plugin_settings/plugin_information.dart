import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_icon.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/dialogs/dialogs.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Presents the plugin's identity with secondary security details on demand.
final class PluginInformation extends StatelessWidget {
  /// Creates the information section for a live installation.
  const PluginInformation({required this.plugin, super.key});

  /// Installation whose user-facing identity is displayed.
  final InstalledPlugin plugin;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.settings;

    return SaCard(
      child: SaSection(
        icon: const SaIcon(icon: AppIcons.info),
        title: SaText(t.information),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: AppSpacing.s12,
              children: [
                PluginIcon(icon: plugin.manifest.icon, dimension: 80),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SaText(plugin.manifest.name, style: AppTextStyle.titleSmall),
                      SaButton.text(
                        icon: AppIcons.copy,
                        label: SaText(plugin.manifest.id.value),
                        onPressed: () =>
                            Clipboard.setData(ClipboardData(text: plugin.manifest.id.value)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s12),
            SaText('${t.version}: ${plugin.manifest.version}', style: AppTextStyle.bodyMedium),
            const SizedBox(height: AppSpacing.s8),
            Align(
              alignment: Alignment.centerLeft,
              child: SaButton.text(
                iconAlignment: SaIconAlignment.end,
                icon: AppIcons.info,
                label: SaText(plugin.signer.i18n),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => PluginSignatureDialog(plugin: plugin),
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: SaButton.text(
                iconAlignment: SaIconAlignment.end,
                icon: AppIcons.info,
                label: SaText(t.permissions.title),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => PluginPermissionsDialog(
                    hosts: plugin.manifest.permissions.network?.hosts ?? const [],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.s12),
            if (plugin.readiness == PluginReadiness.configurationRequired ||
                plugin.readiness == PluginReadiness.incompatible)
              SaText.icon(
                plugin.readiness.i18n,
                icon: AppIcons.info,
                style: AppTextStyle.bodyMedium.copyWith(color: context.appColors.warning),
              ),
          ],
        ),
      ),
    );
  }
}
