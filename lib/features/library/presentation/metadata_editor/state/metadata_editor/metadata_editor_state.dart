part of 'metadata_editor_controller.dart';

/// The latest local membership and a stable, field-addressable editor draft.
final class MetadataEditorState extends Equatable {
  const MetadataEditorState._({
    this.entry,
    this.loaded = false,
    this.fields = const {},
    this.saving = false,
    this.failure,
  });

  /// Latest committed observation, null when unavailable.
  final LibraryEntry? entry;

  /// Whether initial observation has completed.
  final bool loaded;

  /// Snapshot of independently editable fields.
  final Map<MetadataField<Object>, MetadataDraft> fields;

  /// Whether the atomic commit is in flight.
  final bool saving;

  /// Last local storage or observation failure.
  final AppFailure? failure;

  /// Whether the editor needs an exit guard.
  bool get dirty => fields.values.any((field) => field.dirty);

  /// Whether the current draft can be submitted.
  bool get canSave =>
      entry != null && !saving && dirty && !fields.values.any((field) => field.invalid);

  /// Whether any replacement or clear is available to restore.
  bool get canRestore => fields.values.any((field) => field.canRestore);

  MetadataEditorState _with({
    Map<MetadataField<Object>, MetadataDraft>? fields,
    bool saving = false,
    AppFailure? failure,
  }) => MetadataEditorState._(
    entry: entry,
    loaded: true,
    fields: fields == null ? this.fields : Map.unmodifiable(fields),
    saving: saving,
    failure: failure,
  );

  @override
  List<Object?> get props => [entry, loaded, fields, saving, failure];
}
