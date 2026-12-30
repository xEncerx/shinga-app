import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/router/app_router.dart';
import 'package:shinga/features/settings/presentation/view/settings_appearance_page.dart';
import 'package:shinga/features/settings/presentation/view/settings_page.dart';
import 'package:shinga/features/sync/presentation/widgets/review_badge.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Root of the settings stack; Interface is the default detail.
@RoutePage()
class SettingsMainPage extends StatelessWidget {
  /// Creates the settings landing page.
  const SettingsMainPage({super.key});

  @override
  Widget build(BuildContext context) =>
      SettingsLayout.splitOf(context) ? const SettingsAppearancePage() : const SettingsCategories();
}

/// Navigation rail or compact index driven by the nested stack.
class SettingsCategories extends StatelessWidget {
  /// Creates the category picker.
  const SettingsCategories({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final settingsT = t.settings;
    final split = SettingsLayout.splitOf(context);
    final router = AutoRouter.of(context, watch: true);
    final categories = [
      (
        const SettingsAppearanceRoute(),
        settingsT.appearance.title,
        const SaIconSource.huge(HugeIconsStrokeRounded.paintBoard),
      ),
      (const SettingsReadingRoute(), settingsT.reader.title, AppIcons.book),
      (
        const SyncRoute(),
        t.sync.title,
        const SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
      ),
      (
        const SettingsNetworkRoute(),
        settingsT.network.title,
        const SaIconSource.huge(HugeIconsStrokeRounded.internet),
      ),
    ];
    final selected =
        router.stackData
            .map((data) => data.name)
            .where((name) => categories.any((entry) => entry.$1.routeName == name))
            .lastOrNull ??
        SettingsAppearanceRoute.name;
    final rows = [
      for (final (route, label, icon) in categories)
        _Category(
          label: label,
          icon: icon,
          badge: route is SyncRoute,
          selected: split ? route.routeName == selected : null,
          onTap: () async {
            if (!split) {
              await router.push(route);
              return;
            }
            if (selected == route.routeName) {
              if (router.stack.length > 2) router.popUntilRouteWithName(route.routeName);
              return;
            }
            await router.replaceAll([const SettingsMainRoute(), route]);
          },
        ),
    ];

    return SaNavigationScaffold(
      appBar: AppBar(
        centerTitle: false,
        automaticallyImplyLeading: false,
        title: SaText(settingsT.sectionName, style: AppTextStyle.headlineSmall.emphasized),
      ),
      body: SingleChildScrollView(
        primary: false,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s16),
            child: split
                ? Column(spacing: AppSpacing.s4, children: rows)
                : SaListGroup(children: rows),
          ),
        ),
      ),
    );
  }
}

class _Category extends StatelessWidget {
  const _Category({
    required this.label,
    required this.icon,
    required this.badge,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final SaIconSource icon;
  final bool badge;
  final bool? selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = selected == true;
    final leading = SaIcon(
      icon: icon,
      color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
    );
    return Semantics(
      selected: selected,
      child: SaListTile(
        constraints: BoxConstraints(minHeight: selected == null ? 64 : 52),
        borderRadius: AppRadius.full,
        tileColor: active ? colors.primaryContainer : null,
        leading: badge ? ReviewBadge(child: leading) : leading,
        title: SaText(
          label,
          style: active
              ? AppTextStyle.titleMedium.emphasized.copyWith(color: colors.onPrimaryContainer)
              : AppTextStyle.titleMedium,
        ),
        trailing: selected == null ? const SaIcon(icon: AppIcons.forward) : null,
        onTap: onTap,
      ),
    );
  }
}
