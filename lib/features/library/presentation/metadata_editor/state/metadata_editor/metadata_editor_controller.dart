import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/application/application.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/metadata_editor/metadata_draft.dart';

part 'metadata_editor_state.dart';

/// Owns the editor draft and its prepared cover until commit or close.
final class MetadataEditorCubit extends Cubit<MetadataEditorState> {
  /// Starts observing one local membership without contacting its source.
  MetadataEditorCubit(this._library, this.id, this._locale, {EntryTarget? opened})
    : _target = opened,
      super(const MetadataEditorState._()) {
    final LibraryId identity;
    try {
      identity = LibraryId(id);
    } on FormatException {
      emit(const MetadataEditorState._(loaded: true));
      return;
    }
    if (opened != null && opened.id != identity) {
      emit(const MetadataEditorState._(loaded: true));
      return;
    }
    _subscription = _library.store
        .watchEntry(identity)
        .listen(
          _observe,
          onError: (Object error, StackTrace stack) {
            if (error is Error) addError(error, stack);
            if (!_closing) emit(state._with(saving: state.saving, failure: libraryFailure(error)));
          },
        );
  }

  final LibraryApplication _library;

  /// Durable membership identity, also used to resolve saved artwork.
  final String id;
  final LocaleTag _locale;
  EntryTarget? _target;
  StreamSubscription<LibraryEntry?>? _subscription;
  bool _closing = false;
  Future<bool>? _savingWork;

  void _observe(LibraryEntry? observed) {
    if (_closing) return;
    _target ??= observed?.target;
    final entry = observed?.target.binding == _target?.binding ? observed : null;
    var fields = state.fields;
    if (entry != null && fields.isEmpty) {
      final dates = PublicationDates(_locale.language);
      fields = Map.unmodifiable({
        for (final field in MetadataField.values)
          field: MetadataDraft.start(
            field,
            entry.metadata.value(field, _locale.value),
            inherited: entry.metadata.override(field).isInherited,
            dates: dates,
          ),
      });
    } else if (entry != null) {
      Map<MetadataField<Object>, MetadataDraft>? changed;
      for (final item in fields.values) {
        final next = item.observe(inherited: entry.metadata.override(item.field).isInherited);
        if (next != item) (changed ??= {...fields})[item.field] = next;
      }
      if (changed != null) fields = Map.unmodifiable(changed);
    }
    emit(MetadataEditorState._(entry: entry, loaded: true, fields: fields, saving: state.saving));
  }

  bool get _editable => !_closing && !state.saving && state.entry != null;

  /// Stages a new value for a single field.
  void change(MetadataField<Object> field, Object? value) {
    if (!_editable) return;
    final current = state.fields[field]!;
    final next = current.change(value);
    if (next != current) emit(state._with(fields: {...state.fields, field: next}));
  }

  /// Discards just this field's unsaved edits.
  void undo(MetadataField<Object> field) {
    if (!_editable) return;
    emit(state._with(fields: {...state.fields, field: state.fields[field]!.undo()}));
  }

  /// Restores one field or the whole form without making an immediate write.
  void restore([MetadataField<Object>? field]) {
    if (!_editable) return;
    final fields = {...state.fields};
    for (final item in state.fields.values) {
      if (!item.canRestore || field != null && item.field != field) continue;
      fields[item.field] = item.restore(
        item.field.sourceValue(state.entry!.snapshot, _locale.value),
      );
    }
    emit(state._with(fields: fields));
  }

  /// Atomically saves valid changes and retains the draft on failure.
  Future<bool> save() {
    if (_closing || _savingWork != null || !state.canSave) return Future.value(false);
    return _savingWork = _save().whenComplete(() => _savingWork = null);
  }

  Future<bool> _save() async {
    final fields = state.fields;
    emit(state._with(saving: true));
    AppFailure? failure;
    try {
      await _library.store.metadata(_target!, [
        for (final item in fields.values) ?item.edit,
      ], cover: fields[MetadataField.cover]!.prepared);
    } on Object catch (error, stack) {
      if (error is Error) addError(error, stack);
      failure = libraryFailure(error);
      if (error is! LibraryStorageFailure || !error.committed) {
        if (!_closing) emit(state._with(failure: failure));
        return false;
      }
    }
    if (!_closing) {
      emit(
        state._with(
          fields: state.fields.map((field, item) => MapEntry(field, item.committed())),
          failure: failure,
        ),
      );
    }
    return failure == null;
  }

  @override
  Future<void> close() async {
    _closing = true;
    try {
      await _savingWork;
      await _subscription?.cancel();
    } finally {
      await super.close();
    }
  }
}
