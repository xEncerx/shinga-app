import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/i18n/strings.g.dart';

/// Extension on [LibrarySort] to resolve its localized string representation.
extension LibrarySortX on LibrarySort {
  /// Returns the localized string corresponding to this [LibrarySort].
  String get i18n => switch (this) {
    LibraryUpdatedSort() => t.library.sort.updated,
    LibraryYearSort() => t.library.sort.year,
    LibraryTitleSort() => t.library.sort.name,
    LibraryRatingSort() => t.library.sort.rating,
  };
}
