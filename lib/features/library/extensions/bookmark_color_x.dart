import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';

/// Resolves user-edited presentation without reconstructing builtin color rules.
extension BookmarkColorX on LibraryBookmark {
  /// Uses the same persisted ARGB representation for builtin and custom bookmarks.
  Color get highlightColor => Color(argb);
}
