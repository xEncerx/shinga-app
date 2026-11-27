import 'package:material_ui/material_ui.dart';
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
  final TextEditingController _searchController = TextEditingController();
  late List<T> _filteredItems;
  late final Map<Object, T> _selectedItems;

  @override
  void initState() {
    _selectedItems = {
      for (final item in widget.initialSelectedItems) widget.itemIdBuilder(item): item,
    };
    for (final item in widget.items) {
      final id = widget.itemIdBuilder(item);
      if (_selectedItems.containsKey(id)) _selectedItems[id] = item;
    }
    _filteredItems = List.of(widget.items);
    super.initState();
  }

  @override
  void didUpdateWidget(covariant SaSearchableMultiSelectDialog<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final item in widget.items) {
      final id = widget.itemIdBuilder(item);
      if (_selectedItems.containsKey(id)) _selectedItems[id] = item;
    }
    _filter(_searchController.text);
  }

  void _onSearch(String query) {
    setState(() {
      _filter(query);
    });
  }

  void _filter(String query) {
    _filteredItems =
        widget.searchFunction?.call(query).toList() ??
        widget.items
            .where(
              (item) => widget.itemLabelBuilder(item).toLowerCase().contains(query.toLowerCase()),
            )
            .toList();
  }

  void _onReset() {
    setState(() {
      _searchController.clear();
      _selectedItems.clear();
      _filteredItems = List.of(widget.items);
    });
  }

  void _onApply() => Navigator.of(context).pop(List<T>.of(_selectedItems.values));

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SaAppDialog(
      title: Row(
        spacing: AppSpacing.s,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: SaText(widget.title, style: AppTextStyle.title)),
          SaIconButton(
            tooltip: widget.closeLabel,
            icon: const SaIcon(icon: SaIconSource.material(Icons.close)),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.m,
          children: [
            ?widget.header,
            SaTextField(
              controller: _searchController,
              hintText: widget.searchHint,
              prefixIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.search01)),
              onChanged: _onSearch,
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _filteredItems.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
                itemBuilder: (context, index) {
                  final item = _filteredItems[index];
                  final id = widget.itemIdBuilder(item);
                  final isSelected = _selectedItems.containsKey(id);
                  return SaCheckboxListTile(
                    key: ValueKey(id),
                    value: isSelected,
                    title: SaText(
                      widget.itemLabelBuilder(item),
                      style: AppTextStyle.body,
                    ),
                    onChanged: (selected) {
                      setState(() {
                        if (selected == true) {
                          _selectedItems[id] = item;
                        } else {
                          _selectedItems.remove(id);
                        }
                      });
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        SaTextButton(
          onPressed: _onReset,
          child: SaText(widget.resetText),
        ),
        SaPrimaryButton(
          width: 120,
          onPressed: _onApply,
          child: SaText(widget.applyText),
        ),
      ],
    );
  }
}
