import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/widgets/dialog/searchable_selection.dart';
import 'package:ui_kit/ui_kit.dart';

/// A multi-select dialog with search functionality.
///
/// Apply returns an owned [List<T>] without mutating [initialSelectedItems].
/// Reset clears only the copied selection; dismissal returns null.
class SaSearchableMultiSelectDialog<T> extends StatefulWidget {
  /// Creates a [SaSearchableMultiSelectDialog] widget.
  const SaSearchableMultiSelectDialog({
    required this.items,
    required this.itemLabelBuilder,
    required this.itemIdBuilder,
    required this.title,
    required this.searchHint,
    required this.applyText,
    required this.resetText,
    required this.closeLabel,
    required this.allLabel,
    required this.selectedLabel,
    required this.emptyLabel,
    this.searchFunction,
    this.header,
    this.initialSelectedItems = const [],
    super.key,
  });

  /// The list of items to select from.
  final List<T> items;

  /// The initially selected items.
  final List<T> initialSelectedItems;

  /// A function that returns the display label for an item.
  final String Function(T) itemLabelBuilder;

  /// Unique stable identity independent of labels and recreated item instances.
  final Object Function(T) itemIdBuilder;

  /// Close action label.
  final String closeLabel;

  /// Search and selection filter captions.
  final String allLabel;

  /// Selection filter caption.
  final String selectedLabel;

  /// Empty results message.
  final String emptyLabel;

  /// An optional function that performs search on the items.
  ///
  /// If not provided, the dialog will perform a simple case-insensitive substring match on the labels.
  final Iterable<T> Function(String query)? searchFunction;

  /// The title of the dialog.
  final String title;

  /// The hint text for the search field.
  final String searchHint;

  /// The text for the apply button.
  final String applyText;

  /// The text for the reset button.
  final String resetText;

  /// Optional controls shared by the selection, such as its matching mode.
  final Widget? header;

  @override
  State<SaSearchableMultiSelectDialog<T>> createState() => _SaSearchableMultiSelectDialogState<T>();
}

class _SaSearchableMultiSelectDialogState<T> extends State<SaSearchableMultiSelectDialog<T>> {
  late final Map<Object, T> _selectedItems;

  @override
  void initState() {
    super.initState();
    _selectedItems = {
      for (final item in widget.initialSelectedItems) widget.itemIdBuilder(item): item,
    };
    for (final item in widget.items) {
      final id = widget.itemIdBuilder(item);
      if (_selectedItems.containsKey(id)) _selectedItems[id] = item;
    }
  }

  @override
  void didUpdateWidget(covariant SaSearchableMultiSelectDialog<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final item in widget.items) {
      final id = widget.itemIdBuilder(item);
      if (_selectedItems.containsKey(id)) _selectedItems[id] = item;
    }
  }

  @override
  Widget build(BuildContext context) => $SearchableSelection<T>(
    items: widget.items,
    label: widget.itemLabelBuilder,
    searchFunction: widget.searchFunction,
    title: widget.title,
    searchHint: widget.searchHint,
    header: widget.header,
    allLabel: widget.allLabel,
    emptyLabel: widget.emptyLabel,
    includedLabel: widget.selectedLabel,
    included: _selectedItems.length,
    closeLabel: widget.closeLabel,
    applyText: widget.applyText,
    resetText: widget.resetText,
    onReset: () => setState(_selectedItems.clear),
    onApply: () => Navigator.of(context).pop(List<T>.of(_selectedItems.values)),
    intent: (item) => _selectedItems.containsKey(widget.itemIdBuilder(item))
        ? SaSelectionIntent.include
        : SaSelectionIntent.neutral,
    row: (item) {
      final id = widget.itemIdBuilder(item);
      return SaCheckboxListTile(
        key: ValueKey(id),
        value: _selectedItems.containsKey(id),
        title: SaText(widget.itemLabelBuilder(item)),
        onChanged: (selected) => setState(() {
          if (selected == true) {
            _selectedItems[id] = item;
          } else {
            _selectedItems.remove(id);
          }
        }),
      );
    },
  );
}
