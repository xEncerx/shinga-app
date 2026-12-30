import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_logs/plugin_log_tile.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Expansion is tied to retained entry identity, not to filter or display order.
final class PluginLogInteractions extends ChangeNotifier {
  final _expanded = Set<PluginLogEntry>.identity();

  /// Enables the collapse action only for live disclosures.
  bool get canCollapse => _expanded.isNotEmpty;

  /// Collapses even entries currently hidden by a filter.
  void collapse() {
    _expanded.clear();
    notifyListeners();
  }

  void _toggle(PluginLogEntry entry) {
    if (!_expanded.add(entry)) _expanded.remove(entry);
    notifyListeners();
  }
}

/// A bounded lazy journal that retains reading position across ring updates.
final class PluginLogList extends StatefulWidget {
  /// The parent changes the key for a new filter or ordering.
  const PluginLogList({
    required this.entries,
    required this.visible,
    required this.interactions,
    super.key,
  });

  /// All retained entries.
  final List<PluginLogEntry> entries;

  /// Matching entries in display order.
  final List<PluginLogEntry> visible;

  /// Page-owned expansion state.
  final PluginLogInteractions interactions;

  @override
  State<PluginLogList> createState() => _PluginLogListState();
}

class _PluginLogListState extends State<PluginLogList> {
  @override
  void didUpdateWidget(PluginLogList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final expanded = widget.interactions._expanded;
    if (expanded.isNotEmpty) expanded.retainAll(widget.entries);
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).plugins.logs;
    final visible = widget.visible;
    if (visible.isEmpty) {
      return Center(
        child: SaStateMessage.empty(title: widget.entries.isEmpty ? t.empty : t.noMatches),
      );
    }
    return ListenableBuilder(
      listenable: widget.interactions,
      builder: (context, _) {
        final rows = SliverChildBuilderDelegate(
          (context, index) {
            final entry = visible[index];
            return Padding(
              key: ObjectKey(entry),
              padding: const EdgeInsets.only(bottom: AppSpacing.s4),
              child: PluginLogTile(
                entry: entry,
                expanded: widget.interactions._expanded.contains(entry),
                onTap: entry.details == null ? null : () => widget.interactions._toggle(entry),
              ),
            );
          },
          childCount: visible.length,
          findChildIndexCallback: (key) {
            final index = visible.indexOf((key as ObjectKey).value! as PluginLogEntry);
            return index < 0 ? null : index;
          },
        );
        return CustomScrollView(
          slivers: [_JournalRows(entries: visible, delegate: rows)],
        );
      },
    );
  }
}

// A keyed SliverList preserves elements but not the offset of a moved row.
// Use the actual variable-height layout (including open JSON), not a guessed
// row extent or a post-frame jump that would briefly show the wrong entry.
class _JournalRows extends SliverList {
  const _JournalRows({required this.entries, required super.delegate});

  final List<PluginLogEntry> entries;

  @override
  _JournalLayout createRenderObject(BuildContext context) =>
      _JournalLayout(context as SliverMultiBoxAdaptorElement, entries);

  @override
  void updateRenderObject(BuildContext context, _JournalLayout renderObject) {
    renderObject.entries = entries;
  }
}

class _JournalLayout extends RenderSliverList {
  _JournalLayout(RenderSliverBoxChildManager manager, this.entries) : super(childManager: manager);

  List<PluginLogEntry> entries;
  PluginLogEntry? _anchor;
  double _start = 0;

  @override
  void performLayout() {
    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    final previous = _anchor;
    final previousStart = _start;
    _anchor = null;
    if (constraints.scrollOffset <= 0) return;
    for (var row = firstChild; row != null; row = childAfter(row)) {
      final start = childScrollOffset(row)!;
      final entry = entries[indexOf(row)];
      if (identical(entry, previous) && start != previousStart) {
        _anchor = entry;
        _start = start;
        geometry = SliverGeometry(scrollOffsetCorrection: start - previousStart);
        return;
      }
      if (_anchor == null && start + row.size.height > constraints.scrollOffset) {
        _anchor = entry;
        _start = start;
      }
    }
  }
}
