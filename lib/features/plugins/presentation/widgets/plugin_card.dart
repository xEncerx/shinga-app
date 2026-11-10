import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/core/router/app_router.dart';
import 'package:shinga/features/plugins/domain/domain.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_icon.dart';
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

  /// Fixed width for the card.
  static const double defaultWidth = 130;

  /// Fixed height for the card.
  static const double defaultHeight = 180;

  @override
  Widget build(BuildContext context) {
    final pluginIcon = plugin.manifest.icon;
    final color = _highlightColor(context);

    return SizedBox(
      width: defaultWidth,
      height: defaultHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildBackdrop(context, color),
          Card(
            margin: const EdgeInsets.fromLTRB(AppSpacing.xs, AppSpacing.xs, AppSpacing.xs, 28),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                PluginIcon(icon: pluginIcon, dimension: 60),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  child: SaText(
                    plugin.manifest.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: AppTextStyle.title,
                  ),
                ),
              ],
            ),
          ),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => context.router.push(SourceHomeRoute(source: plugin.reference)),
                mouseCursor: SystemMouseCursors.click,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            child: _buildSignerBadge(context),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SaIconButton(
              tooltip: Translations.of(context).plugins.settings.title,
              visualDensity: VisualDensity.compact,
              icon: const SaIcon(
                icon: SaIconSource.material(Icons.settings),
                size: 22,
              ),
              onPressed: () => context.router.push(PluginInfoRoute(reference: plugin.reference)),
            ),
          ),
        ],
      ),
    );
  }

  Color _highlightColor(BuildContext context) {
    if (!plugin.enabled) return context.colors.surfaceContainerHighest;

    var hash = 0;
    for (final unit in plugin.manifest.id.value.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final accent = HSLColor.fromColor(context.colors.primary);
    return accent.withHue((accent.hue + hash % 360) % 360).toColor();
  }

  Widget _buildBackdrop(BuildContext context, Color color) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: FractionallySizedBox(
        heightFactor: 2 / 3,
        widthFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                color,
                color.withValues(alpha: 0.5),
                color.withValues(alpha: 0),
              ],
            ),
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: SaText(
                'v${plugin.manifest.version}',
                maxLines: 1,
                style: AppTextStyle.bodyBold.copyWith(color: color.foreground(context)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSignerBadge(BuildContext context) {
    final icon = switch (plugin.signer) {
      PluginSignerStatus.shingaDeveloper => Icons.verified,
      PluginSignerStatus.trustedPublisher => Icons.verified_user,
      PluginSignerStatus.unknownSigned => Icons.key,
      PluginSignerStatus.unsigned => Icons.key_off,
      PluginSignerStatus.invalid => Icons.gpp_bad,
    };
    final label = plugin.signer.i18n;
    return Tooltip(
      message: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: SaIcon(
            icon: SaIconSource.material(icon),
            size: 20,
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
