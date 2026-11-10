import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/search/domain/search_history_repository.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared scope-independent history view; storage remains behind the owner.
class SearchHistory extends StatelessWidget {
  /// Receives only the active scope's committed entries.
  const SearchHistory({
    required this.entries,
    required this.onSelected,
    required this.onDelete,
    required this.onClear,
    super.key,
  });

  /// Committed newest-first queries.
  final List<SearchHistoryEntry> entries;

  /// Immediately searches and promotes the selected query.
  final ValueChanged<String> onSelected;

  /// Removes one exact query in the selected scope.
  final ValueChanged<String> onDelete;

  /// Clears only the active scope.
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    if (entries.isEmpty) {
      return SaStateMessage.info(
        title: t.search.history.empty,
        description: t.search.history.invitation,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
      itemCount: entries.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SaText(t.search.history.title, style: AppTextStyle.body),
                SaTextButton(onPressed: onClear, child: SaText(t.common.clear)),
              ],
            ),
          );
        }
        final entry = entries[index - 1];
        return SaListTile(
          title: SaText(entry.query, style: AppTextStyle.body),
          tileColor: Colors.transparent,
          trailing: SaIconButton(
            tooltip: t.search.history.delete,
            icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.trash)),
            onPressed: () => onDelete(entry.query),
          ),
          onTap: () => onSelected(entry.query),
        );
      },
    );
  }
}
