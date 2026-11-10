import 'package:material_ui/material_ui.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shows authenticated signature metadata without presenting unknown keys as trusted.
final class PluginSignatureDialog extends StatelessWidget {
  /// Creates signature details for a concrete installation.
  const PluginSignatureDialog({required this.plugin, super.key});

  /// Installation with verified signer metadata.
  final InstalledPlugin plugin;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final description = switch (plugin.signer) {
      PluginSignerStatus.shingaDeveloper ||
      PluginSignerStatus.trustedPublisher => s.signature.signed,
      PluginSignerStatus.unknownSigned => s.signature.unknown,
      PluginSignerStatus.unsigned => s.signature.unsigned,
      PluginSignerStatus.invalid => s.signature.invalid,
    };

    return SaAppDialog(
      title: SaText(s.signature.title),
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 640),
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.m,
          children: [
            SaText(plugin.signer.i18n, style: AppTextStyle.titleM),
            SaText(description, style: AppTextStyle.bodyL),
            const SaDivider(),
            if (plugin.signerKey case final key?) ...[
              SaText(s.signature.publicKey, style: AppTextStyle.titleS),
              SelectionArea(child: SaText(key, style: AppTextStyle.body)),
            ],
            SaText(s.signature.digest, style: AppTextStyle.titleS),
            SelectionArea(child: SaText(plugin.digest, style: AppTextStyle.body)),
          ],
        ),
      ),
      actions: [
        SaTextButton(onPressed: () => Navigator.of(context).pop(), child: SaText(t.common.close)),
      ],
    );
  }
}
