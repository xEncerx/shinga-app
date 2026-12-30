import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/features/plugins/presentation/infrastructure/plugin_log_text.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// One diagnostic entry. Details disclosure does not affect clipboard content.
final class PluginLogTile extends StatelessWidget {
  /// Displays the retained redacted entry.
  const PluginLogTile({
    required this.entry,
    required this.expanded,
    required this.onTap,
    super.key,
  });

  /// Installation-scoped data.
  final PluginLogEntry entry;

  /// Whether JSON is visible.
  final bool expanded;

  /// Null for entries without details.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins;
    final time = entry.time.toLocal();
    final clock = [
      time.hour,
      time.minute,
      time.second,
    ].map((part) => part.toString().padLeft(2, '0')).join(':');
    final color = switch (entry.level) {
      'debug' => context.colors.onSurfaceVariant,
      'info' => context.colors.primary,
      'warn' => context.appColors.warning,
      _ => context.colors.error,
    };
    final timestamp = SaText(
      clock,
      style: AppTextStyle.bodySmall.copyWith(color: context.colors.onSurfaceVariant),
    );
    final level = SaText(
      entry.level.toUpperCase(),
      style: AppTextStyle.labelMedium.emphasized.copyWith(color: color),
    );
    final message = SaText(entry.message, style: AppTextStyle.bodyMedium);
    final copy = Tooltip(
      message: t.logs.copy,
      child: SaCopyButton(
        padding: EdgeInsets.zero,
        getTextToCopy: () => entry.copyText,
        copiedMessage: t.settings.copied,
        copyFailedMessage: t.settings.copyFailed,
        child: const SaIcon(icon: AppIcons.copy),
      ),
    );
    final toggle = onTap == null
        ? null
        : Semantics(
            expanded: expanded,
            child: SaIconButton.standard(
              tooltip: expanded ? t.logs.collapse : t.logs.expand,
              icon: expanded ? AppIcons.collapse : AppIcons.expand,
              onPressed: onTap,
            ),
          );
    return Material(
      color: context.colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.r12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.r12),
            onTap: onTap,
            canRequestFocus: false,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s6,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
                  if (constraints.maxWidth >= AppBreakpoints.tablet * scale) {
                    return Row(
                      spacing: AppSpacing.s8,
                      children: [
                        SizedBox(width: 72 * scale, child: timestamp),
                        SizedBox(width: 60 * scale, child: level),
                        Expanded(child: message),
                        ?toggle,
                        copy,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(spacing: AppSpacing.s8, children: [level, timestamp]),
                          ),
                          ?toggle,
                          copy,
                        ],
                      ),
                      message,
                      const SizedBox(height: AppSpacing.s6),
                    ],
                  );
                },
              ),
            ),
          ),
          if (expanded && entry.details != null)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.s8),
              child: SaCard(
                color: context.colors.surfaceContainerHigh,
                padding: const EdgeInsets.all(AppSpacing.s12),
                child: SelectionArea(
                  child: SaText(entry.formattedDetails!, style: AppTextStyle.bodyMedium),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
