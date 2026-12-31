import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/title_detail/presentation/source_transfer/state/candidate/candidate_controller.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Localized reason a source cannot be selected.
extension CandidateAvailabilityX on CandidateAvailability {
  /// Available sources have no restriction message.
  String? i18n(Translations t) {
    final transfer = t.titleDetail.transfer;
    return switch (this) {
      CandidateAvailability.available => null,
      CandidateAvailability.current => transfer.same,
      CandidateAvailability.occupied => transfer.occupied,
      CandidateAvailability.missing => transfer.missing,
    };
  }
}

/// Formats only the populated reading markers.
extension ProgressX on Progress {
  /// Resolves the checkpoint for the current language.
  String i18n(Translations t) {
    final checkpointT = t.titleDetail.checkpointDialog;
    return [
      if (volume.isNotEmpty) checkpointT.volumeValue(value: volume),
      if (chapter.isNotEmpty) checkpointT.chapterValue(value: chapter),
    ].join(' · ');
  }
}
