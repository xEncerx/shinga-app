import 'package:material_ui/material_ui.dart';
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
    required this.neutralLabel,
    required this.includeLabel,
    this.excludeLabel,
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

  /// Neutral action for each item.
  final String neutralLabel;

  /// Inclusion action for each item.
  final String includeLabel;

  /// Exclusion action; null disallows exclusion.
  ///
  /// Initial excluded entries are rejected when exclusion is unavailable.
  final String? excludeLabel;

  /// Optional controls shared by the selection, independent of item filtering.
  final Widget? header;

  @override
  State<SaSearchableIntentDialog<T>> createState() => _SaSearchableIntentDialogState<T>();
}

class _SaSearchableIntentDialogState<T> extends State<SaSearchableIntentDialog<T>> {
  final _search = TextEditingController();
  late final Map<Object, SaSelectionIntent> _draft;

  @override
  void initState() {
    super.initState();
    if (widget.excludeLabel == null &&
        widget.initialSelection.containsValue(SaSelectionIntent.exclude)) {
      throw ArgumentError('Excluded entries require an exclusion label.');
    }
    _draft = Map.of(widget.initialSelection)
      ..removeWhere((_, intent) => intent == SaSelectionIntent.neutral);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items
        .where(
          (item) =>
              widget.itemLabelBuilder(item).toLowerCase().contains(_search.text.toLowerCase()),
        )
        .toList();
    return SaAppDialog(
      title: Row(
        children: [
          Expanded(child: SaText(widget.title, style: AppTextStyle.title)),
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
          spacing: AppSpacing.s,
          children: [
            ?widget.header,
            SaTextField(
              controller: _search,
              hintText: widget.searchHint,
              onChanged: (_) => setState(() {}),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final id = widget.itemIdBuilder(item);
                  return SaIntentSwitchListTile(
                    key: ValueKey(id),
                    title: widget.itemLabelBuilder(item),
                    value: _draft[id] ?? SaSelectionIntent.neutral,
                    neutralLabel: widget.neutralLabel,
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
              ),
            ),
          ],
        ),
      ),
      actions: [
        SaTextButton(
          onPressed: () => setState(() {
            _draft.clear();
            _search.clear();
          }),
          child: SaText(widget.resetText),
        ),
        SaPrimaryButton(
          onPressed: () => Navigator.of(context).pop(Map<Object, SaSelectionIntent>.of(_draft)),
          child: SaText(widget.applyText),
        ),
      ],
    );
  }
}
