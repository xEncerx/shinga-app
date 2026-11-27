import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_logs/plugin_log_tile.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Commands for the list's local expansion and clipboard interaction.
final class PluginLogInteractions {
  Future<void> Function(List<PluginLogEntry>)? _copy;
  VoidCallback? _collapse;

  /// Copies entries in the supplied display order.
  Future<void> copy(List<PluginLogEntry> entries) async {
    final copy = _copy;
    if (copy != null) await copy(entries);
  }

  /// Collapses all retained entries.
  void collapse() => _collapse?.call();
}

/// Renders a bounded projection and retains expansion above lazy rows.
final class PluginLogList extends StatefulWidget {
  /// Creates a list for the current screen state.
  const PluginLogList({
    required this.entries,
    required this.visible,
    required this.interactions,
    required this.onFailure,
    super.key,
  });

  /// All retained entries in display order.
  final List<PluginLogEntry> entries;

  /// Filtered entries in the same order.
  final List<PluginLogEntry> visible;

  /// The screen's narrow list-interaction endpoint.
  final PluginLogInteractions interactions;

  /// Reports clipboard errors.
  final VoidCallback onFailure;

  @override
  State<PluginLogList> createState() => _PluginLogListState();
}

final class _PluginLogListState extends State<PluginLogList> {
  final _expanded = Set<PluginLogEntry>.identity();

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    widget.interactions._copy = _copyEntries;
    widget.interactions._collapse = _collapseAll;
  }

  void _detach(PluginLogInteractions interactions) {
    interactions
      .._copy = null
      .._collapse = null;
  }

  @override
  void didUpdateWidget(PluginLogList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.interactions, widget.interactions)) {
      _detach(oldWidget.interactions);
      _attach();
    }
    final retained = Set<PluginLogEntry>.identity()..addAll(widget.entries);
    _expanded.removeWhere((entry) => !retained.contains(entry));
  }

  @override
  void dispose() {
    _detach(widget.interactions);
    super.dispose();
  }

  String _format(PluginLogEntry entry) {
    final header = '${entry.time.toLocal().toIso8601String()} [${entry.level}] ${entry.message}';
    if (!_expanded.contains(entry) || entry.details == null) return header;
    return '$header\n${const JsonEncoder.withIndent('  ').convert(entry.details)}';
  }

  Future<void> _copyEntries(List<PluginLogEntry> entries) async {
    try {
      await Clipboard.setData(ClipboardData(text: entries.map(_format).join('\n\n')));
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'plugin logs'),
      );
      if (mounted) widget.onFailure();
    }
  }

  void _collapseAll() => setState(_expanded.clear);

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.logs;
    if (widget.visible.isEmpty) {
      return Center(
        child: SaStateMessage.empty(title: widget.entries.isEmpty ? t.empty : t.noMatches),
      );
    }
    return CustomScrollView(
      slivers: [
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final entry = widget.visible[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: PluginLogTile(
                  key: ObjectKey(entry),
                  entry: entry,
                  expanded: _expanded.contains(entry),
                  onTap: entry.details == null
                      ? null
                      : () => setState(() {
                          if (!_expanded.add(entry)) _expanded.remove(entry);
                        }),
                  onCopy: () => _copyEntries([entry]),
                ),
              );
            },
            childCount: widget.visible.length,
          ),
        ),
      ],
    );
  }
}
