import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Explains current manifest network requests without exposing historical grants.
final class PluginPermissionsDialog extends StatelessWidget {
  /// Creates read-only details for the requested domains.
  const PluginPermissionsDialog({required this.hosts, super.key});

  /// Host patterns requested by the installed manifest.
  final List<NetworkHostPattern> hosts;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return SaAppDialog(
      title: SaText(t.plugins.settings.permissions.title),
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 560),
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.s8,
          children: [
            SaText(
              hosts.isEmpty
                  ? t.plugins.settings.permissions.empty
                  : t.plugins.settings.permissions.description,
              style: AppTextStyle.bodyMedium,
            ),
            for (final host in hosts)
              SelectionArea(child: SaText('- $host', style: AppTextStyle.bodyMedium)),
          ],
        ),
      ),
      actions: [
        SaButton.text(onPressed: () => context.router.pop(), label: SaText(t.common.close)),
      ],
    );
  }
}
