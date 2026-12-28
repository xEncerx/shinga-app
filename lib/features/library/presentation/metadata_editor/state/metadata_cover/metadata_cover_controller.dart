import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/library/application/library_assets.dart';

part 'metadata_cover_state.dart';

/// Owns the current picker selection independently of saved artwork.
final class MetadataCoverCubit extends Cubit<MetadataCoverState> {
  /// Borrows the normalizer for this interaction.
  MetadataCoverCubit(this._assets) : super(const MetadataCover$Idle());
  final LibraryAssets _assets;
  Future<void>? _work;
  bool _closing = false;
  int _generation = 0;

  /// Keeps the previous selection available if normalization fails.
  Future<void> prepare(String path) {
    if (_closing || _work != null) return Future.value();
    return _work = _prepare(path, ++_generation).whenComplete(() => _work = null);
  }

  Future<void> _prepare(String path, int generation) async {
    final previous = state.prepared;
    emit(MetadataCover$Pending(previous));
    try {
      final result = await _assets.prepareCover(path);
      if (generation == _generation) emit(MetadataCover$Ready(result));
    } on Exception {
      if (generation == _generation) emit(MetadataCover$Failure(previous));
    }
  }

  /// Invalidates pending work when switching input modes.
  Future<void> clear() async {
    _generation++;
    if (!_closing) emit(const MetadataCover$Idle());
  }

  /// Moves the immutable selection into an editor draft.
  PreparedCover? take() {
    final result = state.prepared;
    _generation++;
    emit(const MetadataCover$Idle());
    return result;
  }

  @override
  Future<void> close() async {
    _closing = true;
    _generation++;
    await _work;
    await super.close();
  }
}
