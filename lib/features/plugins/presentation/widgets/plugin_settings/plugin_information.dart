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

    return SaSectionCard(
      contentPadding: const EdgeInsets.all(AppSpacing.l),
      headerIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.info)),
      headerLabel: SaText(
        t.information,
        style: AppTextStyle.titleL,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: AppSpacing.m,
            children: [
              PluginIcon(icon: plugin.manifest.icon, dimension: 80),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SaText(plugin.manifest.name, style: AppTextStyle.titleM),
                    SaTextButton.icon(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
                      foregroundColor: context.colors.onSurfaceVariant,
                      icon: const SaIcon(
                        icon: SaIconSource.material(Icons.copy_outlined),
                        size: 18,
                      ),
                      label: SaText(plugin.manifest.id.value, style: AppTextStyle.body),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: plugin.manifest.id.value)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.m),
          SaText('${t.version}: ${plugin.manifest.version}', style: AppTextStyle.bodyL),
          const SizedBox(height: AppSpacing.s),
          Align(
            alignment: Alignment.centerLeft,
            child: SaTextButton.icon(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
              foregroundColor: context.colors.onSurface,
              iconAlignment: SaIconAlignment.end,
              icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.info), size: 18),
              label: SaText(plugin.signer.i18n, style: AppTextStyle.bodyL),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => PluginSignatureDialog(plugin: plugin),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: SaTextButton.icon(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
              foregroundColor: context.colors.onSurface,
              iconAlignment: SaIconAlignment.end,
              icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.info), size: 18),
              label: SaText(t.permissions.title, style: AppTextStyle.bodyL),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => PluginPermissionsDialog(
                  hosts: plugin.manifest.permissions.network?.hosts ?? const [],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.m),
          if (plugin.readiness == PluginReadiness.configurationRequired ||
              plugin.readiness == PluginReadiness.incompatible)
            SaText.icon(
              plugin.readiness.i18n,
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.info),
              style: AppTextStyle.bodyL.copyWith(color: context.appColors.warning),
            ),
        ],
      ),
    );
  }
}
