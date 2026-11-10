import 'package:shinga/core/failures/failures.dart';
import 'package:shinga/core/storage/storage_exception.dart';
import 'package:shinga/core/types/types.dart';

/// Maps infrastructure exceptions to [AppFailure] and wraps async calls
/// in [Either], keeping repositories free of try/catch boilerplate.
///
/// Usage in a repository method:
/// ```dart
/// Future<Either<AppFailure, User>> login(Credentials c) =>
///     ExceptionMapper.guard(() => _remote.login(c.toDto()));
/// ```
abstract final class ExceptionMapper {
  /// Executes [call] and maps any thrown exception to [Left<AppFailure>].
  ///
  /// Returns [Right<T>] on success, [Left<AppFailure>] on failure.
  static Future<Either<AppFailure, T>> guard<T>(
    Future<T> Function() call,
  ) async {
    try {
      return Right(await call());
    } on AppFailure catch (failure) {
      return Left(failure);
    } on StorageException catch (e) {
      return Left(_fromStorageException(e));
    }
  }

  /// Executes a command and maps any thrown exception to [Left<AppFailure>].
  ///
  /// This keeps successful commands free of synthetic return values.
  static Future<Either<AppFailure, void>> guardVoid(
    Future<void> Function() call,
  ) async {
    try {
      await call();
      return const Right(null);
    } on AppFailure catch (failure) {
      return Left(failure);
    } on StorageException catch (e) {
      return Left(_fromStorageException(e));
    }
  }

  static AppFailure _fromStorageException(StorageException e) {
    return switch (e) {
      StorageReadException() => const StorageReadFailure(),
      StorageWriteException() => const StorageWriteFailure(),
      StorageDeleteException() => const StorageDeleteFailure(),
      _ => UnknownStorageFailure(details: e.message),
    };
  }
}
