import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/dialog/searchable_selection.dart';
import 'package:ui_kit/ui_kit.dart';

/// A copied selection keyed by caller-supplied stable identities.
///
/// Apply returns an owned `Map<Object, SaSelectionIntent>`. Neutral entries are
/// absent. Reset affects only the local copy; every dismissal returns null.
/// Item recreation and duplicate labels cannot change identity. Initial entries
/// outside the current item list are retained, including across search changes.
class SaSearchableIntentDialog<T> extends StatefulWidget {
  /// Creates a selection dialog with configurable action labels.
  const SaSearchableIntentDialog({
    required this.items,
    required this.itemIdBuilder,
    required this.itemLabelBuilder,
    required this.initialSelection,
    required this.title,
    required this.searchHint,
    required this.applyText,
    required this.resetText,
    required this.closeLabel,
    required this.allLabel,
    required this.emptyLabel,
    required this.includedLabel,
    required this.excludedLabel,
    required this.includeLabel,
    required this.excludeLabel,
    this.header,
    super.key,
  });

  /// Available items.
  final List<T> items;

  /// Stable, unique identity independent of display text or instance equality.
  final Object Function(T) itemIdBuilder;

  /// Display text.
  final String Function(T) itemLabelBuilder;

  /// Initial selection, copied once on opening rather than mutated in place.
  final Map<Object, SaSelectionIntent> initialSelection;

  /// Title text.
  final String title;

  /// Search hint text.
  final String searchHint;

  /// Commit action text.
  final String applyText;

  /// Local-reset action text.
  final String resetText;

  /// Dismissal action text.
  final String closeLabel;

  /// Search and selection filter captions.
  final String allLabel;

  /// Empty results message.
  final String emptyLabel;

  /// Positive filter caption.
  final String includedLabel;

  /// Negative filter caption.
  final String excludedLabel;

  /// Inclusion action for each item.
  final String includeLabel;

  /// Exclusion action for each item.
  final String excludeLabel;

  /// Optional controls shared by the selection, independent of item filtering.
  final Widget? header;

  @override
  State<SaSearchableIntentDialog<T>> createState() => _SaSearchableIntentDialogState<T>();
}

class _SaSearchableIntentDialogState<T> extends State<SaSearchableIntentDialog<T>> {
  late final Map<Object, SaSelectionIntent> _draft;

  @override
  void initState() {
    super.initState();
    _draft = Map.of(widget.initialSelection)
      ..removeWhere((_, intent) => intent == SaSelectionIntent.neutral);
  }

  @override
  Widget build(BuildContext context) {
    final included = _draft.values.where((value) => value == SaSelectionIntent.include).length;
    return $SearchableSelection<T>(
      items: widget.items,
      label: widget.itemLabelBuilder,
      title: widget.title,
      searchHint: widget.searchHint,
      header: widget.header,
      allLabel: widget.allLabel,
      emptyLabel: widget.emptyLabel,
      includedLabel: widget.includedLabel,
      excludedLabel: widget.excludedLabel,
      included: included,
      excluded: _draft.length - included,
      closeLabel: widget.closeLabel,
      applyText: widget.applyText,
      resetText: widget.resetText,
      onReset: () => setState(_draft.clear),
      onApply: () => Navigator.of(context).pop(Map<Object, SaSelectionIntent>.of(_draft)),
      intent: (item) => _draft[widget.itemIdBuilder(item)] ?? SaSelectionIntent.neutral,
      row: (item) {
        final id = widget.itemIdBuilder(item);
        return SaIntentSwitchListTile(
          key: ValueKey(id),
          title: widget.itemLabelBuilder(item),
          value: _draft[id] ?? SaSelectionIntent.neutral,
          includeLabel: widget.includeLabel,
          excludeLabel: widget.excludeLabel,
          onChanged: (intent) => setState(() {
            if (intent == SaSelectionIntent.neutral) {
              _draft.remove(id);
            } else {
              _draft[id] = intent;
            }
          }),
        );
      },
    );
  }
}
