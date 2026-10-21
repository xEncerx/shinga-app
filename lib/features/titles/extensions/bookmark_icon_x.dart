import 'package:shinga/features/library/domain/library_models.dart';
import 'package:ui_kit/ui_kit.dart';

/// Maps persisted application icon keys to this frontend's icon implementation.
extension BookmarkIconX on LibraryBookmark {
  // TODO: Map additional user-selectable and custom bookmark icons when supported.
  /// Resolves presentation without storing Flutter identities in SQLite.
  SaIconSource get icon => switch (iconKey) {
    BookmarkIcon.book => const SaIconSource.huge(HugeIconsStrokeRounded.bookOpen02),
    BookmarkIcon.check => const SaIconSource.huge(HugeIconsStrokeRounded.checkmarkCircle02),
    BookmarkIcon.brokenHeart => const SaIconSource.huge(HugeIconsStrokeRounded.heartbreak),
    BookmarkIcon.clock => const SaIconSource.huge(HugeIconsStrokeRounded.clock04),
  };
}
