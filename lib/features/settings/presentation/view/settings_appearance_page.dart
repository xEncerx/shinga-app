import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_content.dart';
import 'package:shinga/features/settings/presentation/widgets/widgets.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The settings page for appearance customization.
@RoutePage()
class SettingsAppearancePage extends StatelessWidget {
  /// Creates a [SettingsAppearancePage] widget.
  const SettingsAppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: SaText('${t.settings.sectionName} | ${t.settings.appearance.title}'),
        leading: const SaBackButton(),
      ),
      body: const SafeArea(
        child: SettingsContent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.l,
            children: [
              AppearanceThemePicker(),
              AppearanceTitleButtonStylePicker(),
            ],
          ),
        ),
      ),
    );
  }
}
