import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/application/application.dart';
import 'package:shinga/features/library/domain/domain.dart';

part 'metadata_editor_state.dart';

/// Owns the editor draft and its prepared cover until commit or close.
final class MetadataEditorCubit extends Cubit<MetadataEditorState> {
  /// Starts observing one local membership without contacting its source.
  MetadataEditorCubit(this._library, this.id, this.locale, {EntryTarget? opened})
    : super(const MetadataEditorState()) {
    final LibraryId identity;
    try {
      identity = LibraryId(id);
    } on FormatException {
      emit(const MetadataEditorState(loaded: true));
      return;
    }
    if (opened != null && opened.id != identity) {
      emit(const MetadataEditorState(loaded: true));
      return;
    }
    _target = opened;
    _subscription = _library.store
        .watchEntry(identity)
        .listen(
          (entry) {
            if (entry != null && _baseline == null) {
              _target ??= entry.target;
              _baseline = {
                for (final field in MetadataField.values.where((f) => f != MetadataField.cover))
                  field: _format(entry.metadata.value(field, locale.value)),
              };
            }
            if (!isClosed) {
              emit(state.copyWith(entry: entry, clearEntry: entry == null, loaded: true));
            }
          },
          onError: (Object error, StackTrace stack) {
            if (error is Error) addError(error, stack);
            if (!isClosed) {
              emit(
                state.copyWith(
                  loaded: true,
                  failure: libraryFailure(error),
                  unexpectedFailure: error is Error,
                ),
              );
            }
          },
        );
  }

  final LibraryApplication _library;
  EntryTarget? _target;

  /// Durable membership identity.
  final String id;

  /// Locale used for inherited values in this draft.
  final LocaleTag locale;
  StreamSubscription<LibraryEntry?>? _subscription;
  bool _closing = false;
  Future<bool>? _savingWork;
  Map<MetadataField<Object>, String?>? _baseline;
  final _resetBaseline = <MetadataField<Object>, String?>{};

  String? _format(Object? value) => switch (value) {
    null => null,
    List<String>() => value.join('\n'),
    DateTime() => value.toIso8601String().substring(0, 10),
    _ => value.toString(),
  };

  /// Stages a replacement text or explicit clear.
  void change(MetadataField<Object> field, String? value) {
    if (state.saving || _closing) return;
    final draft = {...state.draft};
    final resets = {...state.resets}..remove(field);
    final hasReset = _resetBaseline.containsKey(field);
    final baseline = hasReset ? _resetBaseline[field] : _baseline?[field];
    // Null and empty both render as a blank input; restoring that appearance
    // retains the original clear, empty replacement, or inheritance intent.
    if ((value ?? '') == (baseline ?? '')) {
      draft.remove(field);
      if (hasReset && state.entry?.metadata.override(field).isInherited == false) {
        resets.add(field);
      }
    } else {
      draft[field] = value;
    }
    emit(
      state.copyWith(
        draft: draft,
        resets: resets,
        invalid: false,
        clearFailure: true,
      ),
    );
  }

  /// Stages inheritance from the latest local source snapshot.
  void reset(MetadataField<Object> field) {
    if (state.saving || _closing) return;
    final entry = state.entry;
    if (entry == null) return;
    _resetBaseline[field] = _format(field.sourceValue(entry.snapshot, locale.value));
    final resets = {...state.resets}..remove(field);
    if (state.entry?.metadata.override(field).isInherited == false) resets.add(field);
    emit(
      state.copyWith(
        draft: {...state.draft}..remove(field),
        resets: resets,
        invalid: false,
        clearFailure: true,
      ),
    );
  }

  /// Replaces the in-memory artwork draft.
  Future<void> setCover({PreparedCover? prepared, MetadataEdit<LibraryCover>? edit}) async {
    if (state.saving || _closing) return;
    final inheritsAlready =
        edit?.isInherited == true &&
        state.entry?.metadata.override(MetadataField.cover).isInherited == true;
    emit(
      state.copyWith(
        cover: prepared,
        clearCover: prepared == null,
        coverEdit: inheritsAlready ? null : edit,
        clearCoverEdit: edit == null || inheritsAlready,
        clearFailure: true,
      ),
    );
  }

  Object _parse(MetadataField<Object> field, String text) {
    if (field == MetadataField.title) {
      if (text.trim().isEmpty) throw const FormatException('Title is required');
      return text;
    }
    if (field == MetadataField.alternativeTitles ||
        field == MetadataField.authors ||
        field == MetadataField.genres ||
        field == MetadataField.categories) {
      return List<String>.unmodifiable(
        text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty),
      );
    }
    if (field == MetadataField.chapterCount || field == MetadataField.volumeCount) {
      final value = int.tryParse(text);
      if (value == null || value < 0) throw const FormatException('Invalid count');
      return value;
    }
    if (field == MetadataField.publicationStart || field == MetadataField.publicationEnd) {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
        throw const FormatException('Invalid date');
      }
      final year = int.parse(text.substring(0, 4));
      final month = int.parse(text.substring(5, 7));
      final day = int.parse(text.substring(8, 10));
      final date = DateTime.utc(year, month, day);
      if (date.year != year || date.month != month || date.day != day) {
        throw const FormatException('Invalid date');
      }
      return date;
    }
    return text;
  }

  /// Validates and atomically saves the draft, retaining it on failure.
  Future<bool> save() {
    if (_closing || _savingWork != null) return Future.value(false);
    return _savingWork = _save().whenComplete(() => _savingWork = null);
  }

  Future<bool> _save() async {
    if (state.saving || state.entry == null || _closing) return false;
    final patch = <MetadataField<Object>, MetadataEdit<Object>>{};
    try {
      for (final field in state.resets) {
        patch[field] = field.inherit();
      }
      for (final item in state.draft.entries) {
        patch[item.key] = item.value == null
            ? item.key.clear()
            : item.key.replace(_parse(item.key, item.value!));
      }
      if (state.coverEdit case final edit?) patch[MetadataField.cover] = edit;
    } on FormatException {
      emit(state.copyWith(invalid: true));
      return false;
    }
    emit(state.copyWith(saving: true, invalid: false, clearFailure: true));
    try {
      if (patch.isNotEmpty || state.cover != null) {
        await _library.store.metadata(_target!, patch.values.toList(), cover: state.cover);
      }
      if (!isClosed) {
        emit(
          state.copyWith(
            saving: false,
            draft: {},
            resets: {},
            clearCover: true,
            clearCoverEdit: true,
          ),
        );
      }
      return true;
    } on Object catch (error, stack) {
      if (error is Error) addError(error, stack);
      if (!isClosed) {
        final committed = error is LibraryStorageFailure && error.committed;
        if (committed) {
          for (final item in state.draft.entries) {
            _baseline![item.key] = item.value;
          }
          for (final field in state.resets) {
            _baseline![field] = _resetBaseline[field];
          }
          _resetBaseline.clear();
        }
        emit(
          state.copyWith(
            saving: false,
            draft: committed ? {} : state.draft,
            resets: committed ? {} : state.resets,
            clearCover: committed,
            clearCoverEdit: committed,
            failure: libraryFailure(error),
            unexpectedFailure: error is Error,
          ),
        );
      }
      return false;
    }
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
