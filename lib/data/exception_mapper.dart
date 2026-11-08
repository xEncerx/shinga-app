import 'dart:io';

import 'package:dio/dio.dart';
import 'package:shinga/core/types/types.dart';
import 'package:shinga/data/exceptions/storage_exception.dart';
import 'package:shinga/domain/failures/failures.dart';
import 'package:webview_guardian/webview_guardian.dart';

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
    } on DioException catch (e) {
      return Left(_fromDioException(e));
    } on SocketException {
      return const Left(NoInternetFailure());
    } on StorageException catch (e) {
      return Left(_fromStorageException(e));
    } on Exception catch (e) {
      return Left(UnknownNetworkFailure(details: e.toString()));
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
    } on DioException catch (e) {
      return Left(_fromDioException(e));
    } on SocketException {
      return const Left(NoInternetFailure());
    } on StorageException catch (e) {
      return Left(_fromStorageException(e));
    } on Exception catch (e) {
      return Left(UnknownNetworkFailure(details: e.toString()));
    }
  }

  static AppFailure _fromDioException(DioException e) {
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => const ConnectionTimeoutFailure(),
      DioExceptionType.connectionError => const NoInternetFailure(),
      _ => const UnknownNetworkFailure(),
    };
  }

  static AppFailure _fromStorageException(StorageException e) {
    return switch (e) {
      StorageReadException() => const StorageReadFailure(),
      StorageWriteException() => const StorageWriteFailure(),
      StorageDeleteException() => const StorageDeleteFailure(),
      _ => UnknownStorageFailure(details: e.message),
    };
  }

  /// Maps a [WebViewError] to its corresponding application failure.
  static AppFailure fromWebViewError(WebViewError e) {
    return switch (e) {
      FilterFetchFailed() => const FilterFetchFailure(),
      CacheRestoreFailed() => const CacheRestoreFailure(),
      EngineBuildFailed() => const EngineBuildFailure(),
      EngineInitFailed() => const EngineInitFailure(),
      IsolateCrashError() => const WebViewIsolateCrashFailure(),
    };
  }
}
