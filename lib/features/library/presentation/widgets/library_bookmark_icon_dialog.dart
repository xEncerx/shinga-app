import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/i18n/extensions/bookmark_icon_i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Returns a bookmark icon immediately without committing the editor draft.
final class LibraryBookmarkIconDialog extends StatelessWidget {
  /// Highlights the editor's current selection without changing it on dismissal.
  const LibraryBookmarkIconDialog({required this.selectedIcon, super.key});

  /// The draft selection, independent of the persisted bookmark.
  final BookmarkIcon selectedIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selectedStyle = IconButton.styleFrom(
      backgroundColor: colors.secondaryContainer.withValues(alpha: 0.2),
      foregroundColor: colors.onSecondaryContainer,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: colors.primary.withValues(alpha: 0.5),
        ),
        borderRadius: BorderRadiusGeometry.circular(AppRadius.xl),
      ),
    );
    return SaAppDialog(
      constraints: const BoxConstraints(maxWidth: 400),
      insetPadding: const EdgeInsets.all(AppSpacing.l),
      contentPadding: const EdgeInsets.all(AppSpacing.m),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: GridView.builder(
          primary: false,
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 56,
          ),
          itemCount: BookmarkIcon.values.length,
          itemBuilder: (context, index) {
            final icon = BookmarkIcon.values[index];
            final selected = icon == selectedIcon;
            return SaIconButton(
              tooltip: icon.i18n(Translations.of(context)),
              icon: SaIcon(icon: icon.icon),
              isSelected: selected,
              style: selected ? selectedStyle : null,
              onPressed: () => Navigator.of(context).pop(icon),
            );
          },
        ),
      ),
    );
  }
}
