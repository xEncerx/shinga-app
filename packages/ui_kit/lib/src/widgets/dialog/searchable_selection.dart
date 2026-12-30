import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared viewport and query state. Selection and result type belong to the caller.
class $SearchableSelection<T> extends StatefulWidget {
  /// Builds local filters over the supplied selection.
  const $SearchableSelection({
    required this.items,
    required this.label,
    required this.intent,
    required this.row,
    required this.title,
    required this.searchHint,
    required this.allLabel,
    required this.emptyLabel,
    required this.includedLabel,
    required this.included,
    required this.closeLabel,
    required this.resetText,
    required this.applyText,
    required this.onReset,
    required this.onApply,
    this.excludedLabel,
    this.excluded = 0,
    this.header,
    this.searchFunction,
    super.key,
  });

  /// Options in display order.
  final List<T> items;

  /// Searchable text.
  final String Function(T) label;

  /// Current selection for one option.
  final SaSelectionIntent Function(T) intent;

  /// Option interaction.
  final Widget Function(T) row;

  /// Dialog heading.
  final String title;

  /// Query prompt.
  final String searchHint;

  /// Unfiltered view.
  final String allLabel;

  /// Empty results.
  final String emptyLabel;

  /// Positive filter.
  final String includedLabel;

  /// Dismissal tooltip.
  final String closeLabel;

  /// Reset caption.
  final String resetText;

  /// Commit caption.
  final String applyText;

  /// Negative filter when supported.
  final String? excludedLabel;

  /// Positive count across the draft.
  final int included;

  /// Negative count across the draft.
  final int excluded;

  /// Clears the draft.
  final VoidCallback onReset;

  /// Commits the draft.
  final VoidCallback onApply;

  /// Optional matching policy.
  final Widget? header;

  /// Custom query matching.
  final Iterable<T> Function(String)? searchFunction;

  @override
  State<$SearchableSelection<T>> createState() => _SearchableSelectionState<T>();
}

class _SearchableSelectionState<T> extends State<$SearchableSelection<T>> {
  final _query = TextEditingController();
  SaSelectionIntent? _filter;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text.toLowerCase();
    final matches = query.isEmpty
        ? widget.items
        : widget.searchFunction?.call(_query.text) ??
              widget.items.where((item) => widget.label(item).toLowerCase().contains(query));
    final visible = _filter == null && matches is List<T>
        ? matches
        : [
            for (final item in matches)
              if (_filter == null || widget.intent(item) == _filter) item,
          ];
    return SaAppDialog(
      insetPadding: const EdgeInsets.all(AppSpacing.s12),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.s16,
        AppSpacing.s12,
        AppSpacing.s16,
        AppSpacing.s12,
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      content: SizedBox(
        width: 560,
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.s12,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SaText(
                          widget.title,
                          style: AppTextStyle.titleLarge.copyWith(color: context.colors.onSurface),
                        ),
                      ),
                      SaIconButton.standard(
                        tooltip: widget.closeLabel,
                        icon: AppIcons.close,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  ?widget.header,
                  SaTextField(
                    controller: _query,
                    hintText: widget.searchHint,
                    prefixIcon: const SaIcon(icon: AppIcons.search),
                    onChanged: (_) => setState(() {}),
                  ),
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s4,
                    children: [
                      SaChip(
                        label: widget.allLabel,
                        selected: _filter == null,
                        onTap: () => setState(() => _filter = null),
                      ),
                      SaChip(
                        label: '${widget.includedLabel} · ${widget.included}',
                        selected: _filter == SaSelectionIntent.include,
                        onTap: () => setState(() => _filter = SaSelectionIntent.include),
                      ),
                      if (widget.excludedLabel case final excluded?)
                        SaChip(
                          label: '$excluded · ${widget.excluded}',
                          negative: true,
                          selected: _filter == SaSelectionIntent.exclude,
                          onTap: () => setState(() => _filter = SaSelectionIntent.exclude),
                        ),
                    ],
                  ),
                  const SizedBox(),
                ],
              ),
            ),
            if (visible.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.s24),
                  child: Center(child: SaText(widget.emptyLabel)),
                ),
              )
            else
              SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (_, index) => widget.row(visible[index]),
              ),
          ],
        ),
      ),
      actions: [
        SaButton.text(
          onPressed: () {
            setState(() {
              _query.clear();
              _filter = null;
            });
            widget.onReset();
          },
          label: SaText(widget.resetText),
        ),
        SaButton.filled(onPressed: widget.onApply, label: SaText(widget.applyText)),
      ],
    );
  }
}
