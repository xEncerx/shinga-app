import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/core/types/types.dart';
import 'package:shinga/features/settings/domain/models/app_settings.dart';

/// A repository that handles application settings operations.
abstract class AppSettingsRepository {
  /// Retrieves the current application settings.
  Future<Either<AppFailure, AppSettings>> getSettings();

  /// Saves the given application settings.
  Future<Either<AppFailure, void>> saveSettings(AppSettings settings);

  /// Atomically transforms the latest committed settings snapshot.
  ///
  /// The callback runs inside the storage transaction and must be synchronous
  /// and free of external side effects. Unrelated concurrent changes survive.
  Future<Either<AppFailure, void>> updateSettings(
    AppSettings Function(AppSettings current) update,
  );

  /// Watches committed snapshots, emitting defaults when no row exists.
  ///
  /// Storage errors are emitted by the stream. Cancellation does not close
  /// the repository or its borrowed database.
  Stream<AppSettings> watchSettings();
}
