import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Resolves builtin names in presentation without persisting translated labels.
extension BookmarkI18n on LibraryBookmark {
  /// Keeps user names verbatim; null resets a builtin to its current translation.
  String i18n(Translations t) => nameOverride ?? builtinKey!.i18n(t);
}

/// Resolves the automatic name independently of an edited label.
extension BuiltinBookmarkX on BuiltinBookmark {
  /// Current localized default for this builtin.
  String i18n(Translations t) => switch (this) {
    BuiltinBookmark.reading => t.library.bookmarks.reading,
    BuiltinBookmark.completed => t.library.bookmarks.completed,
    BuiltinBookmark.dropped => t.library.bookmarks.dropped,
    BuiltinBookmark.planning => t.library.bookmarks.planning,
  };
}
