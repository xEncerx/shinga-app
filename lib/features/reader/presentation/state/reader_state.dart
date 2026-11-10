part of 'reader_controller.dart';

/// The visible browser controls and loading progress.
sealed class ReaderState extends Equatable {
  /// Creates a browser state snapshot.
  const factory ReaderState({
    bool isLoading,
    bool canGoBack,
    bool canGoForward,
    double progress,
  }) = _ReaderState;

  const ReaderState._({
    required this.isLoading,
    required this.canGoBack,
    required this.canGoForward,
    required this.progress,
  });

  /// Whether the browser is loading.
  final bool isLoading;

  /// Whether the browser can navigate backward.
  final bool canGoBack;

  /// Whether the browser can navigate forward.
  final bool canGoForward;

  /// Current loading fraction.
  final double progress;

  /// Replaces selected fields of this snapshot.
  ReaderState copyWith({bool? isLoading, bool? canGoBack, bool? canGoForward, double? progress}) =>
      ReaderState(
        isLoading: isLoading ?? this.isLoading,
        canGoBack: canGoBack ?? this.canGoBack,
        canGoForward: canGoForward ?? this.canGoForward,
        progress: progress ?? this.progress,
      );

  @override
  List<Object?> get props => [isLoading, canGoBack, canGoForward, progress];
}

final class _ReaderState extends ReaderState {
  const _ReaderState({
    super.isLoading = true,
    super.canGoBack = false,
    super.canGoForward = false,
    super.progress = 0,
  }) : super._();
}
