part of 'candidate_controller.dart';

/// Live eligibility of the selected destination.
enum CandidateAvailability {
  /// Destination can be selected.
  available,

  /// Destination is the current binding.
  current,

  /// Another membership occupies the destination.
  occupied,

  /// The original membership was removed.
  missing,
}

/// Source acquisition and availability state.
sealed class CandidateState extends Equatable {
  const CandidateState();

  @override
  List<Object?> get props => [];
}

/// Source data or availability is loading.
final class CandidateState$Loading extends CandidateState {
  /// Creates the loading state.
  const CandidateState$Loading();
}

/// Acquisition or availability failed.
final class CandidateState$Failure extends CandidateState {
  /// Creates the failure state.
  const CandidateState$Failure();
}

/// Source metadata and live availability are ready.
final class CandidateState$Ready extends CandidateState {
  /// Creates a ready projection.
  const CandidateState$Ready(this.details, this.availability, this.origin, this.bookmark);

  /// Source-only details.
  final Snapshot details;

  /// Effective presentation observed with the origin.
  final LibraryBookmark? bookmark;

  /// Current destination eligibility.
  final CandidateAvailability availability;

  /// Current committed origin from the same watch as availability.
  final LibraryEntry? origin;

  @override
  List<Object?> get props => [details, availability, origin, bookmark];
}
