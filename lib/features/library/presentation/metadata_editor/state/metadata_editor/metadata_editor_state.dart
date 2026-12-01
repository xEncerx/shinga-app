part of 'metadata_editor_controller.dart';

/// Immutable local draft and latest committed library entry.
final class MetadataEditorState extends Equatable {
  /// Captures the latest local entry and uncommitted field intents.
  const MetadataEditorState({
    this.entry,
    this.loaded = false,
    this.draft = const {},
    this.resets = const {},
    this.cover,
    this.coverEdit,
    this.saving = false,
    this.invalid = false,
    this.failure,
    this.unexpectedFailure = false,
  });

  /// Latest observed local membership, or null when unavailable.
  final LibraryEntry? entry;

  /// Whether the first local observation has completed.
  final bool loaded;

  /// Null is explicit clear; absent fields are untouched.
  final Map<LibraryField<Object>, String?> draft;

  /// Fields explicitly reset to inheritance.
  final Set<LibraryField<Object>> resets;

  /// Preparation owned by this draft.
  final PreparedCover? cover;

  /// Staged URL or inheritance intent for the cover.
  final LibraryOverride<LibraryCover>? coverEdit;

  /// Whether the atomic commit is in flight.
  final bool saving;

  /// Whether input validation failed.
  final bool invalid;

  /// Most recent expected library failure.
  final LibraryFailure? failure;

  /// Whether an unexpected failure was reported to the observer.
  final bool unexpectedFailure;

  /// Whether any user intent remains uncommitted.
  bool get dirty => draft.isNotEmpty || resets.isNotEmpty || cover != null || coverEdit != null;

  /// Produces an immutable state with the specified changes.
  MetadataEditorState copyWith({
    LibraryEntry? entry,
    bool clearEntry = false,
    bool? loaded,
    Map<LibraryField<Object>, String?>? draft,
    Set<LibraryField<Object>>? resets,
    PreparedCover? cover,
    bool clearCover = false,
    LibraryOverride<LibraryCover>? coverEdit,
    bool clearCoverEdit = false,
    bool? saving,
    bool? invalid,
    LibraryFailure? failure,
    bool? unexpectedFailure,
    bool clearFailure = false,
  }) => MetadataEditorState(
    entry: clearEntry ? null : entry ?? this.entry,
    loaded: loaded ?? this.loaded,
    draft: draft == null ? this.draft : Map.unmodifiable(draft),
    resets: resets == null ? this.resets : Set.unmodifiable(resets),
    cover: clearCover ? null : cover ?? this.cover,
    coverEdit: clearCoverEdit ? null : coverEdit ?? this.coverEdit,
    saving: saving ?? this.saving,
    invalid: invalid ?? this.invalid,
    failure: clearFailure ? null : failure ?? this.failure,
    unexpectedFailure: !clearFailure && (unexpectedFailure ?? this.unexpectedFailure),
  );

  @override
  List<Object?> get props => [
    entry,
    loaded,
    draft,
    resets,
    cover,
    coverEdit,
    saving,
    invalid,
    failure,
    unexpectedFailure,
  ];
}
