import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays read-only Markdown help for a plugin setting.
final class PluginSettingDescriptionDialog extends StatelessWidget {
  /// Creates a localized setting description dialog.
  const PluginSettingDescriptionDialog({required this.title, required this.description, super.key});

  /// Resolved setting label.
  final String title;

  /// Resolved raw Markdown help.
  final String description;

  void _close(BuildContext context) => context.router.pop();

  @override
  Widget build(BuildContext context) => SaAppDialog(
    title: SaText(title, style: AppTextStyle.title),
    constraints: const BoxConstraints(maxWidth: 640),
    scrollable: true,
    content: SizedBox(width: 560, child: SaMarkdown(text: description)),
    actions: [
      SaTextButton(
        onPressed: () => _close(context),
        child: SaText(Translations.of(context).common.close),
      ),
    ],
  );
}
