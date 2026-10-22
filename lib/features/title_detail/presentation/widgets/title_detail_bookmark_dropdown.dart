import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';
import 'package:shinga/features/features.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Presents persisted bookmarks with an explicit optional membership action.
class TitleDetailBookmarkDropdown extends StatelessWidget {
  /// Accepts an explicit selection instead of inventing a membership status.
  const TitleDetailBookmarkDropdown({this.selectedBookmarkId, this.onSelected, super.key});

  /// Selected local dictionary identity, when provided by a library consumer.
  final String? selectedBookmarkId;

  /// Optional action supplied by a membership-aware title consumer.
  final ValueChanged<String>? onSelected;
  @override
  Widget build(BuildContext context) => StreamBuilder<List<LibraryBookmark>>(
    stream: Dependencies.of(context).library.bookmarks.watch(),
    builder: (context, snapshot) => SaDropdown<String>(
      value: selectedBookmarkId,
      items: (snapshot.data ?? const <LibraryBookmark>[])
          .map(
            (bookmark) => SaDropdownItem(
              value: bookmark.id,
              semanticLabel: bookmark.i18n,
              label: SaIconText(
                label: SaText(bookmark.i18n),
                icon: SaIcon(icon: bookmark.icon, size: 20),
              ),
            ),
          )
          .toList(),
      hintText: Translations.of(context).titleDetail.addToBookmarks,
      onChanged: (value) {
        if (value != null) onSelected?.call(value);
      },
    ),
  );
}
