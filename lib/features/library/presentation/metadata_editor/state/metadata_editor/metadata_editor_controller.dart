import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/features/library/application/application.dart';
import 'package:shinga/features/library/domain/domain.dart';

part 'metadata_editor_state.dart';

/// Owns the editor draft and its prepared cover until commit or close.
final class MetadataEditorCubit extends Cubit<MetadataEditorState> {
  /// Starts observing one local membership without contacting its source.
  MetadataEditorCubit(this._library, this.id, this.locale) : super(const MetadataEditorState()) {
    _subscription = _library
        .watchEntry(id)
        .listen(
          (entry) {
            if (entry != null && _baseline == null) {
              _baseline = {
                for (final field in LibraryField.values.where((f) => f != LibraryField.cover))
                  field: _format(entry.metadata.value(field, locale)),
              };
            }
            if (!isClosed) {
              emit(state.copyWith(entry: entry, clearEntry: entry == null, loaded: true));
            }
          },
          onError: (Object error, StackTrace stack) {
            addError(error, stack);
            if (!isClosed) {
              emit(
                state.copyWith(
                  loaded: true,
                  failure: error is LibraryFailure ? error : null,
                  unexpectedFailure: error is! LibraryFailure,
                ),
              );
            }
          },
        );
  }

  final LibraryApplication _library;

  /// Durable membership identity.
  final String id;

  /// Locale used for inherited values in this draft.
  final LocaleTag locale;
  late final StreamSubscription<LibraryEntry?> _subscription;
  bool _closing = false;
  Future<bool>? _savingWork;
  Map<LibraryField<Object>, String?>? _baseline;
  final _resetBaseline = <LibraryField<Object>, String?>{};

  String? _format(Object? value) => switch (value) {
    null => null,
    List<String>() => value.join('\n'),
    DateTime() => value.toIso8601String().substring(0, 10),
    _ => value.toString(),
  };

  /// Stages a replacement text or explicit clear.
  void change(LibraryField<Object> field, String? value) {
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
  void reset(LibraryField<Object> field) {
    if (state.saving || _closing) return;
    final entry = state.entry;
    if (entry == null) return;
    _resetBaseline[field] = _format(field.sourceValue(entry.snapshot.details, locale));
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

  /// Accepts cover ownership, releasing any previous preparation.
  Future<void> setCover({PreparedCover? prepared, LibraryOverride<LibraryCover>? edit}) async {
    if (state.saving || _closing) {
      if (prepared != null) await _discardCover(prepared);
      return;
    }
    final previous = state.cover;
    final inheritsAlready =
        edit?.isInherited == true &&
        state.entry?.metadata.override(LibraryField.cover).isInherited == true;
    emit(
      state.copyWith(
        cover: prepared,
        clearCover: prepared == null,
        coverEdit: inheritsAlready ? null : edit,
        clearCoverEdit: edit == null || inheritsAlready,
        clearFailure: true,
      ),
    );
    if (previous != null && !identical(previous, prepared)) {
      await _discardCover(previous);
    }
  }

  Future<void> _discardCover(PreparedCover cover) async {
    try {
      await _library.assets.discardCover(cover);
    } on Object catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    }
  }

  Object _parse(LibraryField<Object> field, String text) {
    if (field == LibraryField.title) {
      if (text.trim().isEmpty) throw const FormatException('Title is required');
      return text;
    }
    if (field == LibraryField.alternativeTitles ||
        field == LibraryField.authors ||
        field == LibraryField.genres ||
        field == LibraryField.categories) {
      return List<String>.unmodifiable(
        text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty),
      );
    }
    if (field == LibraryField.chapterCount || field == LibraryField.volumeCount) {
      final value = int.tryParse(text);
      if (value == null || value < 0) throw const FormatException('Invalid count');
      return value;
    }
    if (field == LibraryField.publicationStart || field == LibraryField.publicationEnd) {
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
    final patch = <LibraryField<Object>, LibraryOverride<Object>>{};
    try {
      for (final field in state.resets) {
        patch[field] = const LibraryOverride.inherit();
      }
      for (final item in state.draft.entries) {
        patch[item.key] = item.value == null
            ? const LibraryOverride.clear()
            : LibraryOverride.replace(_parse(item.key, item.value!));
      }
      if (state.coverEdit case final edit?) patch[LibraryField.cover] = edit;
    } on FormatException {
      emit(state.copyWith(invalid: true));
      return false;
    }
    emit(state.copyWith(saving: true, invalid: false, clearFailure: true));
    try {
      await _library.edits.metadataPatch(id, patch, cover: state.cover);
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
      addError(error, stack);
      if (!isClosed) {
        emit(
          state.copyWith(
            saving: false,
            failure: error is LibraryFailure ? error : null,
            unexpectedFailure: error is! LibraryFailure,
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
      await _subscription.cancel();
    } finally {
      try {
        final cover = state.cover;
        if (cover != null) await _library.assets.discardCover(cover);
      } finally {
        await super.close();
      }
    }
  }
}
