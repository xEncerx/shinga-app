import 'package:material_ui/material_ui.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shows authenticated signature metadata without presenting unknown keys as trusted.
final class PluginSignatureDialog extends StatelessWidget {
  /// Creates signature details for a concrete installation.
  const PluginSignatureDialog({
    required this.signer,
    required this.signerKey,
    this.digest,
    super.key,
  });

  /// Authenticated classification.
  final PluginSignerStatus signer;

  /// Public key if signed.
  final String? signerKey;

  /// Installed package digest if available.
  final String? digest;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final description = switch (signer) {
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
          spacing: AppSpacing.s12,
          children: [
            SaText(signer.i18n, style: AppTextStyle.titleSmall),
            SaText(description, style: AppTextStyle.bodyMedium),
            const SaDivider(),
            for (final entry in [
              if (signerKey case final key?) (s.signature.publicKey, key),
              if (digest case final hash?) (s.signature.digest, hash),
            ]) ...[
              SaText(entry.$1, style: AppTextStyle.labelLarge),
              SaCopyButton.icon(
                label: SaText(entry.$2),
                iconAlignment: SaIconAlignment.end,
                getTextToCopy: () => entry.$2,
                copiedMessage: s.copied,
                copyFailedMessage: s.copyFailed,
              ),
            ],
          ],
        ),
      ),
      actions: [
        SaButton.text(onPressed: () => Navigator.of(context).pop(), label: SaText(t.common.close)),
      ],
    );
  }
}
