import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/conflicts/state/conflict_controller.dart';
import 'package:shinga/features/library/presentation/widgets/library_cover_image.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Compares only differing values. The enclosing workspace owns the decision.
final class ConflictComparison extends StatefulWidget {
  /// Uses the same controlled values in stacked and adjacent arrangements.
  const ConflictComparison({
    required this.draft,
    required this.enabled,
    required this.onCompare,
    required this.onChoose,
    required this.onFill,
    required this.onKeep,
    super.key,
  });

  /// Current review and choices.
  final ConflictDraft draft;

  /// Whether review is currently actionable.
  final bool enabled;

  /// Requests the next pair without replacing the decision.
  final ValueChanged<int>? onCompare;

  /// Explicit user selection of a preferred copy.
  final ValueChanged<LibraryId> onChoose;

  /// Whether to supplement untouched fields.
  final ValueChanged<bool> onFill;

  /// Confirms this rendered decision.
  final VoidCallback onKeep;

  @override
  State<ConflictComparison> createState() => _ConflictComparisonState();
}

class _ConflictComparisonState extends State<ConflictComparison> {
  List<List<(String, String)>>? _rows;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rows = null;
  }

  @override
  void didUpdateWidget(ConflictComparison oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.draft.review != oldWidget.draft.review) _rows = null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final conflictsT = t.library.conflicts;
    final ConflictComparison(:draft, :enabled, :onChoose, :onFill, :onKeep) = widget;
    final review = draft.review;
    final entries = review.entries;
    final material = MaterialLocalizations.of(context);
    final differences = _rows ??= _differences(review, t, material);
    final index = review.compared;
    final compare = widget.onCompare;

    return SingleChildScrollView(
      key: PageStorageKey(review.conflict.key),
      primary: false,
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.s12,
        children: [
          SaText(conflictsT.choose, style: AppTextStyle.titleLarge),
          if (review.total > 2)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SaIconButton.standard(
                  tooltip: material.previousPageTooltip,
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.arrowLeft01),
                  onPressed: index > 1 && compare != null ? () => compare(index - 1) : null,
                ),
                SaText('${index + 1} / ${review.total}'),
                SaIconButton.standard(
                  tooltip: material.nextPageTooltip,
                  icon: AppIcons.forward,
                  onPressed: index + 1 < review.total && compare != null
                      ? () => compare(index + 1)
                      : null,
                ),
              ],
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns =
                  constraints.maxWidth >=
                      AppBreakpoints.tablet * MediaQuery.textScalerOf(context).scale(16) / 16
                  ? 2
                  : 1;
              final width = columns == 1
                  ? constraints.maxWidth
                  : (constraints.maxWidth - AppSpacing.s8) / 2;

              return Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: [
                  for (final (index, entry) in entries.indexed)
                    SizedBox(
                      width: width,
                      child: _Copy(
                        key: ValueKey(entry.id),
                        index: review.numberOf(entry.target.id) - 1,
                        entry: entry,
                        selected: draft.selected == entry.target.id,
                        lines: differences[index],
                        onSelect: enabled ? () => onChoose(entry.target.id) : null,
                      ),
                    ),
                ],
              );
            },
          ),
          if (review.waiting)
            SaStateMessage.info(title: conflictsT.waiting, compact: true)
          else ...[
            SaCheckboxListTile(
              value: draft.fill,
              enabled: enabled,
              title: SaText(conflictsT.fill),
              onChanged: enabled ? (value) => onFill(value!) : null,
            ),
            if (review.total > 2 && draft.selected != null)
              SaText(conflictsT.selected(number: review.numberOf(draft.selected!))),
            SaText.icon(
              conflictsT.delete(count: review.total - 1),
              icon: AppIcons.delete,
              style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SaButton.filled(
                size: SaButtonSize.medium,
                icon: AppIcons.check,
                onPressed: enabled && draft.selected != null ? onKeep : null,
                label: SaText(conflictsT.keep),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Copy extends StatelessWidget {
  const _Copy({
    required super.key,
    required this.index,
    required this.entry,
    required this.selected,
    required this.lines,
    required this.onSelect,
  });

  final int index;
  final LibraryEntry entry;
  final bool selected;
  final List<(String, String)> lines;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final locale = t.$meta.locale.languageTag;

    return SaCard(
      color: selected ? context.colors.secondaryContainer : context.colors.surfaceContainer,
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.s8,
        children: [
          Semantics(
            checked: selected,
            inMutuallyExclusiveGroup: true,
            child: SaListTile(
              onTap: onSelect,
              tileColor: selected
                  ? context.colors.secondaryContainer
                  : context.colors.surfaceContainerHighest,
              contentPadding: const EdgeInsets.all(AppSpacing.s8),
              leading: LibraryCoverImage(
                entryId: entry.id,
                cover: entry.metadata.value(MetadataField.cover, locale),
                width: 48,
                height: 72,
              ),
              title: SaText(entry.metadata.value(MetadataField.title, locale)!),
              subtitle: SaText(t.library.conflicts.version(number: index + 1)),
              trailing: SaIcon(
                icon: selected
                    ? const SaIconSource.huge(HugeIconsStrokeRounded.radioButton)
                    : const SaIconSource.huge(HugeIconsStrokeRounded.circle),
              ),
            ),
          ),
          for (final (label, value) in lines)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SaText(
                    label,
                    style: AppTextStyle.labelMedium.copyWith(
                      color: selected
                          ? context.colors.onSecondaryContainer
                          : context.colors.onSurfaceVariant,
                    ),
                  ),
                  SaExpandableText(
                    value,
                    expandLabel: t.titleDetail.common.readMoreText,
                    collapseLabel: t.common.fields.hideLabel,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

List<List<(String, String)>> _differences(
  ConflictReview review,
  Translations t,
  MaterialLocalizations material,
) {
  final conflictsT = t.library.conflicts;
  final fieldsT = t.library.metadataEditor;
  final detailT = t.titleDetail;
  final locale = t.$meta.locale.languageTag;
  final group = review.conflict;
  final entries = review.entries;
  if (entries.isEmpty) return const [];
  final lines = List.generate(entries.length, (_) => <(String, String)>[]);

  String format(Object? value) => switch (value) {
    null || '' => conflictsT.clear,
    bool flag => flag ? t.common.yes : t.common.no,
    DateTime time =>
      '${material.formatMediumDate(time)} ${material.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
    List<String> values => values.isEmpty ? conflictsT.clear : values.join('\n'),
    CustomCover$File() => conflictsT.file,
    CustomCover$Url(:final url) => url,
    SourceCover(:final original, :final thumbnail) => [?original, ?thumbnail].join('\n'),
    _ => value.toString(),
  };

  void compare(String label, String Function(int) read, {bool distinct = false}) {
    final values = List.generate(entries.length, read);
    if (!distinct && values.every((value) => value == values.first)) return;
    for (final (i, value) in values.indexed) {
      lines[i].add((label, value));
    }
  }

  void personal<T>(String label, Choice<T>? Function(PersonalState) read) {
    if (!group.differs((e) => read(e.personal))) return;
    compare(label, (i) {
      final choice = read(group.candidates[i].personal);
      return choice == null ? conflictsT.untouched : format(choice.value);
    }, distinct: true);
  }

  if (group.differs((e) => e.personal.bookmark)) {
    compare(
      detailT.transfer.transferDialog.bookmark,
      (i) => review.bookmarks[i].i18n(t),
      distinct: true,
    );
  }

  personal(conflictsT.favorite, (p) => p.favorite);
  personal(detailT.rating.my, (p) => p.rating);
  personal(detailT.note.title, (p) => p.note);

  if (group.differs((e) => e.personal.progress)) {
    compare(detailT.transfer.transferDialog.progress, (i) {
      final value = group.candidates[i].personal.progress?.value;
      if (value == null) return conflictsT.untouched;
      final checkpointT = detailT.checkpointDialog;
      return '${checkpointT.chapter}: ${format(value.chapter)}\n${checkpointT.volume}: ${format(value.volume)}\n${conflictsT.savedUrl}: ${value.urlIntent == null ? conflictsT.untouched : format(value.url)}';
    }, distinct: true);
  }

  final labels = {
    MetadataField.title: fieldsT.name,
    MetadataField.alternativeTitles: fieldsT.aliases,
    MetadataField.description: fieldsT.description,
    MetadataField.cover: conflictsT.cover,
    MetadataField.authors: fieldsT.authors,
    MetadataField.genres: fieldsT.genres,
    MetadataField.categories: fieldsT.categories,
    MetadataField.type: fieldsT.type,
    MetadataField.publicationStatus: fieldsT.status,
    MetadataField.publicationStart: t.library.details.publicationStart,
    MetadataField.publicationEnd: t.library.details.publicationEnd,
    MetadataField.chapterCount: fieldsT.chapters,
    MetadataField.volumeCount: fieldsT.volumes,
  };

  for (final field in MetadataField.values) {
    final label = labels[field]!;
    if (group.differs((e) => e.overrides[field])) {
      compare(label, (i) {
        final edit = group.candidates[i].overrides[field]?.value;
        return edit == null
            ? conflictsT.untouched
            : edit.isInherited
            ? conflictsT.inherit
            : format(edit.value);
      }, distinct: true);
    }
    compare(
      '${conflictsT.source} · $label',
      (i) => format(field.sourceValue(entries[i].snapshot, locale)),
    );
  }

  compare(conflictsT.fetched, (i) => format(entries[i].snapshot.fetchedAt.toLocal()));
  compare(conflictsT.sourceRating, (i) => format(entries[i].snapshot.rating));
  compare(detailT.views, (i) => format(entries[i].snapshot.views));
  compare(t.library.details.sourceFavorites, (i) => format(entries[i].snapshot.favorites));
  compare(conflictsT.scores, (i) => format(entries[i].snapshot.scoredBy));

  return lines;
}
