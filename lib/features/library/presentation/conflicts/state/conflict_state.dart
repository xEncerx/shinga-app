part of 'conflict_controller.dart';

/// The exact decision being edited. Replaced on a changed membership or edit.
typedef ConflictDraft = ({ConflictReview review, LibraryId? selected, bool fill});

/// Coherent list and comparison state across adaptive layouts.
sealed class ConflictState extends Equatable {
  const ConflictState._({
    this.page,
    this.key,
    this.draft,
    this.busy = false,
    this.failed = false,
    this.changed = false,
  });

  /// Current localized prefix and total, absent during initial loading.
  final ({List<ConflictSummary> rows, int total})? page;

  /// Current navigation selection, independent of the preferred copy.
  final SourceKey? key;

  /// Null while waiting for the first coherent observation.
  final ConflictDraft? draft;

  /// A decision or batch inspection is in flight.
  final bool busy;

  /// Recoverable read or publication failure.
  final bool failed;

  /// Reviewed contents changed and need a new decision.
  final bool changed;

  _View _copy({
    ({List<ConflictSummary> rows, int total})? page,
    SourceKey? key,
    ConflictDraft? draft,
    bool? busy,
    bool? failed,
    bool? changed,
    bool navigate = false,
  }) => _View(
    page: page ?? this.page,
    key: navigate ? key : this.key,
    draft: navigate ? null : draft ?? this.draft,
    busy: busy ?? this.busy,
    failed: failed ?? this.failed,
    changed: changed ?? this.changed,
  );
}

final class _View extends ConflictState {
  const _View({
    super.page,
    super.key,
    super.draft,
    super.busy,
    super.failed,
    super.changed,
  }) : super._();

  @override
  List<Object?> get props => [page, key, draft, busy, failed, changed];
}
