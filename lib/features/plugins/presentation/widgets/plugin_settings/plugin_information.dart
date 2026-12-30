import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_identity.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/dialogs/dialogs.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Live installation identity and security controls independent of the draft.
final class PluginInformation extends StatelessWidget {
  /// Uses a standalone switch row in the wide layout.
  const PluginInformation({
    required this.plugin,
    required this.wide,
    required this.onEnabled,
    super.key,
  });

  /// Current installation.
  final InstalledPlugin plugin;

  /// Whether this occupies its own pane.
  final bool wide;

  /// Null while busy or incompatible.
  final ValueChanged<bool>? onEnabled;

  @override
  Widget build(BuildContext context) {
    final s = Translations.of(context).plugins.settings;
    final hosts = plugin.manifest.permissions.network?.hosts ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s12,
      children: [
        SaCard(
          child: PluginIdentity(
            manifest: plugin.manifest,
            centered: wide,
            trailing: wide
                ? null
                : Semantics(
                    label: s.enabled,
                    child: Switch(value: plugin.enabled, onChanged: onEnabled),
                  ),
          ),
        ),
        if (wide)
          SaListGroup(
            children: [
              SaSwitchListTile(
                title: SaText(s.enabled),
                value: plugin.enabled,
                onChanged: onEnabled,
              ),
            ],
          ),
        SaListGroup(
          children: [
            PluginPublisher(
              signer: plugin.signer,
              signerKey: plugin.signerKey,
              digest: plugin.digest,
            ),
            SaListTile(
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.internet)),
              title: SaText(s.permissions.title),
              subtitle: SaText(
                hosts.isEmpty ? s.permissions.empty : s.permissions.count(count: hosts.length),
              ),
              trailing: const SaIcon(icon: AppIcons.forward),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => PluginPermissionsDialog(hosts: hosts),
              ),
            ),
          ],
        ),
        if (plugin.readiness == PluginReadiness.configurationRequired ||
            plugin.readiness == PluginReadiness.incompatible)
          SaText.icon(
            plugin.readiness.i18n,
            icon: AppIcons.warning,
            style: AppTextStyle.bodyMedium.emphasized.copyWith(color: context.colors.onSurface),
          ),
      ],
    );
  }
}
