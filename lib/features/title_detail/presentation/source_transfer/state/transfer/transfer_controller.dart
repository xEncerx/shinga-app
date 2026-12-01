import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/library/library.dart';

part 'transfer_state.dart';

/// Owns the transfer operation and confirmation exclusion.
final class TransferCubit extends Cubit<TransferState> {
  /// Creates an owner for one saved membership.
  TransferCubit(this.library, this.id) : super(const TransferState$Idle());

  /// Application owning the mutation.
  final LibraryApplication library;

  /// Stable membership identity.
  final String id;

  /// Reserves a single confirmation session.
  bool beginConfirmation() {
    if (state is TransferState$Confirming || state is TransferState$Pending) return false;
    emit(const TransferState$Confirming());
    return true;
  }

  /// Releases a dismissed confirmation.
  void cancelConfirmation() {
    if (state is TransferState$Confirming) emit(const TransferState$Idle());
  }

  /// Rechecks the origin and transfers the membership.
  Future<void> transfer(LibraryKey destination, LibraryKey expectedOrigin) async {
    if (state is! TransferState$Confirming) return;
    emit(const TransferState$Pending());
    try {
      if (expectedOrigin == destination) throw LibraryOriginChanged(expectedOrigin, destination);
      await library.transfer(id, destination, expectedOrigin: expectedOrigin);
      if (!isClosed) emit(const TransferState$Success());
    } on Object catch (error, stack) {
      if (error is! LibraryFailure) addError(error, stack);
      if (!isClosed) emit(TransferState$Failure(error));
    }
  }
}
