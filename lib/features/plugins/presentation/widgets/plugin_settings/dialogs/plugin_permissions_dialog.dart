import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_identity.dart';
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
        child: PluginNetworkAccess(hosts: hosts),
      ),
      actions: [
        SaButton.text(onPressed: () => Navigator.of(context).pop(), label: SaText(t.common.close)),
      ],
    );
  }
}
