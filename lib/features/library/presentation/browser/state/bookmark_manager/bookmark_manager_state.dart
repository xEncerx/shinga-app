part of 'bookmark_manager_controller.dart';

/// Independent observation and mutation state, retaining the latest dictionary.
final class BookmarkManagerState extends Equatable {
  /// Creates a dictionary projection.
  const BookmarkManagerState({
    this.observation = const BookmarkObservation$Loading(),
    this.directory,
    this.optimistic,
    this.mutation = const BookmarkMutation$Idle(),
  });

  /// Dictionary observation phase.
  final BookmarkObservation observation;

  /// Live order and effective default from the same observation.
  final BookmarkDirectory? directory;

  /// Optimistic order awaiting observation, if present.
  final List<LibraryBookmark>? optimistic;

  /// Current mutation phase.
  final BookmarkMutation mutation;

  /// Order currently displayed to the user.
  List<LibraryBookmark> get items => optimistic ?? directory?.bookmarks ?? const [];

  /// Replaces independent components of the projection.
  BookmarkManagerState copyWith({
    BookmarkObservation? observation,
    BookmarkDirectory? directory,
    List<LibraryBookmark>? optimistic,
    bool clearOptimistic = false,
    BookmarkMutation? mutation,
  }) => BookmarkManagerState(
    observation: observation ?? this.observation,
    directory: directory ?? this.directory,
    optimistic: clearOptimistic ? null : optimistic ?? this.optimistic,
    mutation: mutation ?? this.mutation,
  );

  @override
  List<Object?> get props => [
    observation,
    directory?.bookmarks,
    directory?.selected,
    optimistic,
    mutation,
  ];
}

/// Dictionary observation phases.
sealed class BookmarkObservation extends Equatable {
  const BookmarkObservation();

  @override
  List<Object?> get props => [];
}

/// Waiting for a snapshot.
final class BookmarkObservation$Loading extends BookmarkObservation {
  /// Creates a loading phase.
  const BookmarkObservation$Loading();
}

/// The dictionary is available.
final class BookmarkObservation$Ready extends BookmarkObservation {
  /// Creates a ready phase.
  const BookmarkObservation$Ready();
}

/// Observation failed.
final class BookmarkObservation$Failure extends BookmarkObservation {
  /// Retains a safe failure.
  const BookmarkObservation$Failure(this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [failure];
}

/// Dictionary mutation phases tied to the initiating surface.
sealed class BookmarkMutation extends Equatable {
  const BookmarkMutation(this.session);

  /// Identity of the initiating interaction.
  final Object? session;

  @override
  List<Object?> get props => [session];
}

/// No mutation is active.
final class BookmarkMutation$Idle extends BookmarkMutation {
  /// Creates an idle phase.
  const BookmarkMutation$Idle() : super(null);
}

/// A mutation is running.
final class BookmarkMutation$Pending extends BookmarkMutation {
  /// Associates pending work with its initiating surface.
  const BookmarkMutation$Pending(super.session);
}

/// A mutation committed.
final class BookmarkMutation$Success extends BookmarkMutation {
  /// Associates success with its initiating surface.
  const BookmarkMutation$Success(super.session);
}

/// A mutation failed while retaining its draft.
class BookmarkMutation$Failure extends BookmarkMutation {
  /// Associates failure with its initiating surface.
  const BookmarkMutation$Failure(super.session, this.failure);

  /// Safe failure category.
  final AppFailure failure;

  @override
  List<Object?> get props => [session, failure];
}

/// Reorder failed; its target can be reconciled with current dictionary items.
final class BookmarkMutation$ReorderFailure extends BookmarkMutation$Failure {
  /// Retains the attempted order for retry.
  const BookmarkMutation$ReorderFailure(super.session, super.failure, this.order);

  /// Attempted item order.
  final List<String> order;

  @override
  List<Object?> get props => [session, failure, order];
}
