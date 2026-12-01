part of 'metadata_cover_controller.dart';

/// Preparation phase and any retained temporary cover.
sealed class MetadataCoverState extends Equatable {
  const MetadataCoverState(this.prepared);

  /// The cover owned by this dialog, if any.
  final PreparedCover? prepared;

  @override
  List<Object?> get props => [prepared];
}

/// No temporary cover is selected.
final class MetadataCover$Idle extends MetadataCoverState {
  /// Creates an empty selection.
  const MetadataCover$Idle() : super(null);
}

/// A replacement cover is being prepared.
final class MetadataCover$Pending extends MetadataCoverState {
  /// Retains the previous preparation while acquiring its replacement.
  const MetadataCover$Pending(super.prepared);
}

/// A prepared cover can be transferred to the editor.
final class MetadataCover$Ready extends MetadataCoverState {
  /// Owns the selected preparation.
  const MetadataCover$Ready(PreparedCover super.prepared);
}

/// Preparation failed and the previous selection remains available.
final class MetadataCover$Failure extends MetadataCoverState {
  /// Retains the previous preparation for retry or application.
  const MetadataCover$Failure(super.prepared);
}
