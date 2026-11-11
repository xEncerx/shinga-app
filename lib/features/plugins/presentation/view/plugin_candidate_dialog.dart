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
    final theme = Theme.of(context);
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
      titlePadding: const EdgeInsets.all(AppSpacing.m).copyWith(bottom: 0),
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 640),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.m)
          .copyWith(bottom: AppSpacing.m),
      content: Column(
        children: [
          SaListTile(
            leading: PluginIcon(icon: candidate.manifest.icon, dimension: 48),
            title: SaText(
              candidate.manifest.name,
              style: AppTextStyle.titleM,
            ),
            subtitle: SaText(
              candidate.manifest.id.value,
              style: AppTextStyle.body,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
            tileColor: Colors.transparent,
          ),
          SaListTile(
            leading: const SaDecoratedIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.blockchain01),
            ),
            title: SaText(
              t.plugins.installationDialog.version,
              style: AppTextStyle.titleS.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            trailing: SaText(
              previousVersion != null && previousVersion != version
                  ? installation.versionChanged(oldVersion: previousVersion, newVersion: version)
                  : version,
              style: AppTextStyle.bodyBold,
            ),
            contentPadding: .zero,
            tileColor: Colors.transparent,
          ),
          SaListTile(
            leading: const SaDecoratedIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.studentCard),
            ),
            title: SaText(
              t.plugins.installationDialog.signer,
              style: AppTextStyle.titleS.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            trailing: Expanded(
              child: SaText(
                candidate.signer.i18n,
                textAlign: TextAlign.end,
                style: AppTextStyle.bodyBold,
              ),
            ),
            contentPadding: const EdgeInsets.only(bottom: AppSpacing.l),
            tileColor: Colors.transparent,
          ),
          SaSectionCard.transparent(
            headerLabel: SaText(
              t.plugins.installationDialog.networkPermission.title,
              style: AppTextStyle.titleM,
            ),
            headerIcon: const SaDecoratedIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.internet),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
              child: Column(
                children: [
                  SaText(
                    t.plugins.installationDialog.networkPermission.description,
                    style: AppTextStyle.body.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (requestedHosts.isEmpty)
                    SaListTile(
                      leading: SaIcon(
                        icon: const SaIconSource.huge(
                          HugeIconsStrokeRounded.cellularNetworkOffline,
                        ),
                        color: theme.colorScheme.primary,
                      ),
                      title: SaText(t.plugins.settings.permissions.empty),
                      tileColor: Colors.transparent,
                      contentPadding: EdgeInsets.zero,
                    )
                  else
                    ...requestedHosts.map(
                      (e) => SaListTile(
                        leading: SaIcon(
                          icon: const SaIconSource.huge(
                            HugeIconsStrokeRounded.link04,
                          ),
                          color: theme.colorScheme.primary,
                        ),
                        title: SaText(e.toString()),
                        tileColor: Colors.transparent,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.m),
          if (warning != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.m),
              child: SaText(
                warning,
                style: AppTextStyle.body.copyWith(color: theme.colorScheme.error),
              ),
            ),
          SaCheckboxListTile(
            value: _approved,
            title: SaText(
              t.plugins.installationDialog.approveMessage,
              style: AppTextStyle.body,
            ),
            onChanged: (value) => setState(() => _approved = value ?? false),
          ),
          const SizedBox(height: AppSpacing.l),
        ],
      ),
      actions: [
        SaTextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: SaText(t.common.cancel),
        ),
        SaPrimaryButton(
          onPressed: _approved ? () => Navigator.of(context).pop(true) : null,
          child: SaText(t.plugins.installationDialog.approve),
        ),
      ],
    );
  }
}
