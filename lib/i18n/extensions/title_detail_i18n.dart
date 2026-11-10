import 'package:shinga/features/title_detail/presentation/widgets/title_detail_edit_dialog.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Localized titles for personal detail editors.
extension TitleDetailEditKindI18n on TitleDetailEditKind {
  /// The semantic dialog title for this edit.
  String get i18n => switch (this) {
    TitleDetailEditKind.note => t.titleDetail.noteDialog.title,
    TitleDetailEditKind.checkpoint => t.titleDetail.checkpointDialog.title,
    TitleDetailEditKind.url => t.titleDetail.editUrlDialog.title,
    TitleDetailEditKind.returnedUrl => t.titleDetail.saveProgressDialog.title,
  };
}
