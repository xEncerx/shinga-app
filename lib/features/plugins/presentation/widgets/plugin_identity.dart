import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_icon.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/dialogs/plugin_signature_dialog.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The exact inspected package and its version or version transition.
final class PluginIdentity extends StatelessWidget {
  /// Uses a centered composition for an independent desktop pane.
  const PluginIdentity({
    required this.manifest,
    this.previousVersion,
    this.trailing,
    this.centered = false,
    super.key,
  });

  /// Inspected metadata.
  final PluginManifest manifest;

  /// Previous installed version, when replacing.
  final String? previousVersion;

  /// Compact installation switch.
  final Widget? trailing;

  /// Stack the icon and name vertically.
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins;
    final version = manifest.version.value;
    final old = previousVersion;
    final icon = PluginIcon(icon: manifest.icon, dimension: centered ? 76 : 48);
    final name = Column(
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        SaText(
          manifest.name,
          style: AppTextStyle.titleMedium.emphasized.copyWith(color: context.colors.onSurface),
          textAlign: centered ? TextAlign.center : TextAlign.start,
        ),
        SaText(
          old != null && old != version
              ? t.installationDialog.versionChanged(oldVersion: old, newVersion: version)
              : 'v$version',
          style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ],
    );
    return Column(
      spacing: AppSpacing.s8,
      children: [
        if (centered) ...[
          icon,
          name,
        ] else
          Row(
            spacing: AppSpacing.s12,
            children: [
              icon,
              Expanded(child: name),
              ?trailing,
            ],
          ),
        SaCopyButton.icon(
          iconAlignment: SaIconAlignment.end,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
          label: SaText(manifest.id.value),
          getTextToCopy: () => manifest.id.value,
          copiedMessage: t.settings.copied,
          copyFailedMessage: t.settings.copyFailed,
        ),
      ],
    );
  }
}

/// Authenticated signer details, shared before and after installation.
final class PluginPublisher extends StatelessWidget {
  /// A package digest is available only for installed packages.
  const PluginPublisher({required this.signer, required this.signerKey, this.digest, super.key});

  /// Host trust classification.
  final PluginSignerStatus signer;

  /// Verified public key, when present.
  final String? signerKey;

  /// Installed package fingerprint.
  final String? digest;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.settings;
    return SaListTile(
      leading: SaIcon(icon: signer.publisherIcon),
      title: SaText(t.publisher),
      subtitle: SaText(signer.i18n),
      trailing: const SaIcon(icon: AppIcons.forward),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => PluginSignatureDialog(signer: signer, signerKey: signerKey, digest: digest),
      ),
    );
  }
}

/// One visual vocabulary for trust states across the library and details.
extension PluginPublisherIcon on PluginSignerStatus {
  /// Never use the verified glyph for an unknown signer.
  SaIconSource get publisherIcon => SaIconSource.huge(switch (this) {
    PluginSignerStatus.shingaDeveloper => HugeIconsStrokeRounded.checkmarkBadge02,
    PluginSignerStatus.trustedPublisher => HugeIconsStrokeRounded.securityCheck,
    PluginSignerStatus.unknownSigned => HugeIconsStrokeRounded.shieldQuestionMark,
    PluginSignerStatus.unsigned => HugeIconsStrokeRounded.shieldMinus,
    PluginSignerStatus.invalid => HugeIconsStrokeRounded.securityBlock,
  });
}

/// Unabridged network permission disclosure.
final class PluginNetworkAccess extends StatelessWidget {
  /// Marks only expansions identified by the host.
  const PluginNetworkAccess({required this.hosts, this.added = const [], super.key});

  /// All requested network hosts.
  final List<NetworkHostPattern> hosts;

  /// Newly requested permission patterns on replacement.
  final List<NetworkHostPattern> added;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.settings.permissions;
    if (hosts.isEmpty) {
      return SaListTile(
        leading: const SaIcon(
          icon: SaIconSource.huge(HugeIconsStrokeRounded.cellularNetworkOffline),
        ),
        title: SaText(t.empty),
      );
    }
    return SaListTile(
      leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.internet)),
      title: SaText(t.network),
      subtitle: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.s4,
          children: [
            for (final host in hosts)
              if (added.contains(host))
                SaText.icon(
                  t.added(host: host.toString()),
                  icon: AppIcons.add,
                  style: AppTextStyle.bodyMedium.emphasized.copyWith(color: context.colors.primary),
                )
              else
                SaText(host.toString(), style: AppTextStyle.bodyMedium),
          ],
        ),
      ),
    );
  }
}
