part of 'transfer_controller.dart';

/// Transfer and confirmation lifecycle.
sealed class TransferState extends Equatable {
  const TransferState();

  @override
  List<Object?> get props => [];
}

/// No operation is active.
final class TransferState$Idle extends TransferState {
  /// Creates the idle state.
  const TransferState$Idle();
}

/// A confirmation dialog owns the selection.
final class TransferState$Confirming extends TransferState {
  /// Creates the confirming state.
  const TransferState$Confirming();
}

/// Transfer is in progress.
final class TransferState$Pending extends TransferState {
  /// Creates the pending state.
  const TransferState$Pending();
}

/// Transfer committed successfully.
final class TransferState$Success extends TransferState {
  /// Creates the success state.
  const TransferState$Success();
}

/// Transfer did not commit.
final class TransferState$Failure extends TransferState {
  /// Retains the typed operation failure.
  const TransferState$Failure(this.error);

  /// Failure raised by the operation.
  final Object error;

  @override
  List<Object?> get props => [error];
}
