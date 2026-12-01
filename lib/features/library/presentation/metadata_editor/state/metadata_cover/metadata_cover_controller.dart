import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/library/application/library_assets.dart';

part 'metadata_cover_state.dart';

/// Owns one dialog's unpublished cover until transfer or cancellation.
final class MetadataCoverCubit extends Cubit<MetadataCoverState> {
  /// Borrows the asset service for this interaction.
  MetadataCoverCubit(this._assets) : super(const MetadataCover$Idle());

  final LibraryAssets _assets;
  Future<void>? _work;
  bool _closing = false;

  /// Prepares a selected image while preserving any previous selection.
  Future<void> prepare(String path) {
    if (_closing || _work != null) return Future.value();
    final work = _prepare(path);
    _work = work;
    return work;
  }

  Future<void> _prepare(String path) async {
    final previous = state.prepared;
    emit(MetadataCover$Pending(previous));
    try {
      final prepared = await _assets.prepareCover(path);
      if (_closing) {
        await _discard(prepared);
        return;
      }
      if (previous != null) await _discard(previous);
      if (_closing) {
        emit(const MetadataCover$Idle());
        await _discard(prepared);
        return;
      }
      _work = null;
      emit(MetadataCover$Ready(prepared));
    } on Object catch (error, stack) {
      _work = null;
      addError(error, stack);
      if (!_closing && !isClosed) emit(MetadataCover$Failure(previous));
    }
  }

  Future<void> _discard(PreparedCover cover) async {
    try {
      await _assets.discardCover(cover);
    } on Object catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    }
  }

  /// Drops a selection when the user switches to a URL.
  Future<void> clear() async {
    final previous = state.prepared;
    emit(const MetadataCover$Idle());
    if (previous != null) await _discard(previous);
  }

  /// Transfers the current preparation to the caller.
  PreparedCover? take() {
    final result = state.prepared;
    emit(const MetadataCover$Idle());
    return result;
  }

  @override
  Future<void> close() async {
    _closing = true;
    await _work;
    final prepared = state.prepared;
    if (prepared != null) await _discard(prepared);
    await super.close();
  }
}
