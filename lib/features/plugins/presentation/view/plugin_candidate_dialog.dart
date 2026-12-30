import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_identity.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Requires a separate explicit decision for every inspected package activation.
final class PluginCandidateDialog extends StatefulWidget {
  /// Receives immutable inspected authority, never picker bytes or runtime access.
  const PluginCandidateDialog({required this.candidate, super.key});

  /// Exact package and previous-installation comparison being approved.
  final PluginInstallDecision candidate;

  @override
  State<PluginCandidateDialog> createState() => _PluginCandidateDialogState();
}

final class _PluginCandidateDialogState extends State<PluginCandidateDialog> {
  bool _approved = false;

  @override
  void didUpdateWidget(PluginCandidateDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.candidate, widget.candidate)) _approved = false;
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final colors = context.colors;
    final candidate = widget.candidate;
    final installation = t.plugins.installationDialog;
    final previousVersion = candidate.previous?.manifest.version.value;
    final warning = switch (candidate.kind) {
      PluginInstallKind.downgrade => installation.downgradeWarning,
      PluginInstallKind.samePrecedence => installation.samePrecedenceWarning,
      PluginInstallKind.cleanReplacement => installation.cleanReplacementWarning,
      _ => null,
    };

    return SaAppDialog(
      title: SaText(t.plugins.installationDialog.title),
      titlePadding: const EdgeInsets.all(AppSpacing.s12),
      scrollable: true,
      constraints: const BoxConstraints.tightFor(width: 504),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12)
          .copyWith(bottom: AppSpacing.s12),
      insetPadding: const EdgeInsets.all(AppSpacing.s16),
      content: Column(
        spacing: AppSpacing.s12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SaCard(
            child: PluginIdentity(manifest: candidate.manifest, previousVersion: previousVersion),
          ),
          PluginPublisher(signer: candidate.signer, signerKey: candidate.signerKey),
          PluginNetworkAccess(
            hosts: candidate.manifest.permissions.network?.hosts ?? const [],
            added: candidate.previous == null ? const [] : candidate.expandedHosts,
          ),
          if (warning != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.s12),
              child: SaText(
                warning,
                style: AppTextStyle.bodyMedium.copyWith(color: colors.error),
              ),
            ),
          SaCheckboxListTile(
            value: _approved,
            title: SaText(t.plugins.installationDialog.approveMessage),
            onChanged: (value) => setState(() => _approved = value ?? false),
          ),
        ],
      ),
      actions: [
        SaButton.text(
          onPressed: () => Navigator.of(context).pop(false),
          label: SaText(t.common.cancel),
        ),
        SaButton.filled(
          onPressed: _approved ? () => Navigator.of(context).pop(true) : null,
          label: SaText(t.plugins.installationDialog.approve),
        ),
      ],
    );
  }
}
