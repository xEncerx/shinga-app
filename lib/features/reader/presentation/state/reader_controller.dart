import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:webview_guardian/webview_guardian.dart';

part 'reader_state.dart';

/// Owns the active reader navigation state and rejects obsolete callbacks.
final class ReaderController extends Cubit<ReaderState> {
  /// Creates the reader state owner.
  ReaderController() : super(const ReaderState());

  WebViewController? _controller;
  int _generation = 0;

  /// The borrowed active browser controller, if attached.
  WebViewController? get controller => _controller;

  /// Attaches a newly created browser controller.
  void attach(WebViewController controller) {
    _controller = controller;
    _generation++;
  }

  /// Marks a new navigation as loading.
  void started() {
    _generation++;
    emit(state.copyWith(isLoading: true));
  }

  /// Publishes the browser's current percentage.
  void progress(int progress) => emit(state.copyWith(progress: progress / 100));

  /// Marks the current navigation as no longer loading.
  void stopped() => emit(state.copyWith(isLoading: false));

  /// Refreshes navigation availability, discarding obsolete results.
  Future<void> updateNavigation() async {
    final generation = ++_generation;
    final controller = _controller;
    try {
      final results = await Future.wait<bool>([
        controller?.canGoBack() ?? Future.value(false),
        controller?.canGoForward() ?? Future.value(false),
      ]);
      if (isClosed || generation != _generation || !identical(controller, _controller)) return;
      emit(state.copyWith(canGoBack: results[0], canGoForward: results[1]));
    } on Object catch (error, stack) {
      if (!isClosed) {
        addError(error, stack);
      } else {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            context: ErrorDescription('while updating reader navigation after shutdown'),
          ),
        );
      }
    }
  }

  @override
  Future<void> close() {
    _generation++;
    _controller = null;
    return super.close();
  }
}
