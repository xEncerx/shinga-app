import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/i18n/strings.g.dart';

/// Resolves builtin names in presentation without persisting translated labels.
extension BookmarkI18n on LibraryBookmark {
  /// Keeps user names verbatim; null resets a builtin to its current translation.
  String get i18n =>
      nameOverride ??
      switch (builtinKey!) {
        BuiltinBookmark.reading => t.userTitles.bookmark.reading,
        BuiltinBookmark.completed => t.userTitles.bookmark.completed,
        BuiltinBookmark.dropped => t.userTitles.bookmark.dropped,
        BuiltinBookmark.planning => t.userTitles.bookmark.planning,
      };
}
