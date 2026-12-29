import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_icon.dart';
import 'package:shinga/i18n/i18n.dart';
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
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final colors = context.colors;
    final candidate = widget.candidate;
    final installation = t.plugins.installationDialog;
    final previousVersion = candidate.previous?.manifest.version.value;
    final version = candidate.manifest.version.value;
    final warning = switch (candidate.kind) {
      PluginInstallKind.downgrade => installation.downgradeWarning,
      PluginInstallKind.samePrecedence => installation.samePrecedenceWarning,
      PluginInstallKind.cleanReplacement => installation.cleanReplacementWarning,
      _ => null,
    };
    final requestedHosts = candidate.manifest.permissions.network?.hosts ?? [];

    return SaAppDialog(
      title: SaText(t.plugins.installationDialog.title),
      titlePadding: const EdgeInsets.all(AppSpacing.s12).copyWith(bottom: 0),
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 640),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12)
          .copyWith(bottom: AppSpacing.s12),
      content: Column(
        children: [
          SaListTile(
            leading: PluginIcon(icon: candidate.manifest.icon, dimension: 48),
            title: SaText(candidate.manifest.name),
            subtitle: SaText(candidate.manifest.id.value),
            contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
          ),
          SaListTile(
            leading: const SaDecoratedIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.blockchain01),
            ),
            title: SaText(
              t.plugins.installationDialog.version,
              style: AppTextStyle.labelMedium.copyWith(color: colors.onSurfaceVariant),
            ),
            trailing: SaText(
              previousVersion != null && previousVersion != version
                  ? installation.versionChanged(oldVersion: previousVersion, newVersion: version)
                  : version,
              style: AppTextStyle.bodyMedium.emphasized,
            ),
            contentPadding: .zero,
          ),
          SaListTile(
            leading: const SaDecoratedIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.studentCard),
            ),
            title: SaText(
              t.plugins.installationDialog.signer,
              style: AppTextStyle.labelMedium.copyWith(color: colors.onSurfaceVariant),
            ),
            trailing: Expanded(
              child: SaText(
                candidate.signer.i18n,
                textAlign: TextAlign.end,
                style: AppTextStyle.bodyMedium.emphasized,
              ),
            ),
            contentPadding: const EdgeInsets.only(bottom: AppSpacing.s16),
          ),
          SaSection(
            title: SaText(t.plugins.installationDialog.networkPermission.title),
            icon: const SaDecoratedIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.internet),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              child: Column(
                children: [
                  SaText(
                    t.plugins.installationDialog.networkPermission.description,
                    style: AppTextStyle.bodyMedium.copyWith(color: colors.onSurfaceVariant),
                  ),
                  if (requestedHosts.isEmpty)
                    SaListTile(
                      leading: SaIcon(
                        icon: const SaIconSource.huge(
                          HugeIconsStrokeRounded.cellularNetworkOffline,
                        ),
                        color: colors.primary,
                      ),
                      title: SaText(t.plugins.settings.permissions.empty),
                      contentPadding: EdgeInsets.zero,
                    )
                  else
                    ...requestedHosts.map(
                      (e) => SaListTile(
                        leading: SaIcon(
                          icon: const SaIconSource.huge(
                            HugeIconsStrokeRounded.link04,
                          ),
                          color: colors.primary,
                        ),
                        title: SaText(e.toString()),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.s12),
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
          const SizedBox(height: AppSpacing.s16),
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
