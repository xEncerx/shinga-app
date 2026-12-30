import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/router/app_router.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_icon.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_identity.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays a plugin with its verified signer and enablement-aware highlight.
class PluginCard extends StatelessWidget {
  /// Creates a card for the current installation snapshot.
  const new({
    required this.plugin,
    super.key,
  });

  /// The installation whose metadata and state are displayed.
  final InstalledPlugin plugin;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.router.push(
          SourceHomeRoute(source: plugin.reference),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.s12,
                    children: [
                      PluginIcon(
                        icon: plugin.manifest.icon,
                        dimension: 60,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SaText(
                              plugin.manifest.name,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.titleMedium.emphasized,
                            ),
                            SaText(
                              'v${plugin.manifest.version}',
                              maxLines: 1,
                              style: AppTextStyle.bodyMedium.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SaIconButton.standard(
                        tooltip: Translations.of(context).plugins.settings.title,
                        icon: AppIcons.settings,
                        onPressed: () => context.router.push(
                          PluginInfoRoute(reference: plugin.reference),
                        ),
                      ),
                    ],
                  ),
                  const SaDivider(),
                  SaIconText(
                    label: SaText(
                      plugin.signer.i18n,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: SaIcon(
                      icon: plugin.signer.publisherIcon,
                    ),
                  ),
                  if (plugin.readiness != PluginReadiness.ready) ...[
                    const SizedBox(height: AppSpacing.s8),
                    SaText.icon(
                      plugin.readiness.i18n,
                      icon: plugin.readiness == PluginReadiness.disabled
                          ? AppIcons.info
                          : AppIcons.warning,
                      style: AppTextStyle.labelMedium.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              width: double.infinity,
              height: 3,
              child: ColoredBox(color: _highlightColor(context)),
            ),
          ],
        ),
      ),
    );
  }

  Color _highlightColor(BuildContext context) {
    if (!plugin.enabled) {
      return context.colors.surfaceContainerHighest;
    }
    var hash = 0;

    for (final unit in plugin.manifest.id.value.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }

    final accent = HSLColor.fromColor(context.colors.primary);
    return accent.withHue((accent.hue + hash % 360) % 360).toColor();
  }
}
