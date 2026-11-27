import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays one log entry with controlled expansion and copying.
final class PluginLogTile extends StatelessWidget {
  /// Keeps expansion and clipboard actions with the owning list.
  const PluginLogTile({
    required this.entry,
    required this.expanded,
    required this.onCopy,
    this.onTap,
    super.key,
  });

  /// The retained diagnostic entry to display.
  final PluginLogEntry entry;

  /// Whether structured details are visible.
  final bool expanded;

  /// Toggles details when the tile can be expanded.
  final VoidCallback? onTap;

  /// Copies the entry using the current expansion policy.
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final time = entry.time.toLocal();
    final clock =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';
    final color = switch (entry.level) {
      'debug' => context.loggerColors.debug,
      'info' => context.loggerColors.info,
      'warn' => context.loggerColors.warning,
      _ => context.loggerColors.error,
    };

    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        onTap: onTap,
        child: Material(
          shape: RoundedRectangleBorder(
            side: BorderSide(color: color),
            borderRadius: BorderRadius.circular(AppRadius.m),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.s),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SaText(
                        '${entry.level} | $clock',
                        style: AppTextStyle.bodyL.copyWith(color: color),
                      ),
                      SaText(entry.message),
                      if (expanded && entry.details != null)
                        SaText(const JsonEncoder.withIndent('  ').convert(entry.details)),
                    ],
                  ),
                ),
                SaIconButton(
                  tooltip: Translations.of(context).plugins.logs.copy,
                  icon: SaIcon(
                    icon: const SaIconSource.huge(HugeIconsStrokeRounded.copy01),
                    color: color,
                  ),
                  onPressed: onCopy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
