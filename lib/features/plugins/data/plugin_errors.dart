part of 'plugin_application.dart';

AppFailure? _expectedPluginFailure(Object error) => switch (error) {
  AppFailure() => error,
  PluginZipException(:final failure) => switch (failure) {
    PluginZipFailure.passwordRequired => const PluginArchivePasswordRequired(),
    PluginZipFailure.decryptionFailed => const PluginArchiveDecryptionFailed(),
    PluginZipFailure.corrupt => const PluginArchiveCorrupt(),
    PluginZipFailure.unsupported => const PluginArchiveUnsupported(),
    PluginZipFailure.unsafe => const PluginArchiveUnsafe(),
    PluginZipFailure.tooLarge => const PluginArchiveTooLarge(),
  },
  PluginPackageReadException(:final failure, :final relativePath, :final maxBytes) =>
    PluginPackageReadRejected(failure, relativePath, maxBytes),
  PluginSettingsConflict() => const PluginSettingsRevisionConflict(),
  PluginSettingsInvalid() => const PluginSettingsRejected(),
  PluginKeyUnavailable() => const PluginSecretKeyUnavailable(),
  FileSystemException() => const PluginPersistenceUnavailable(),
  _ => null,
};

Future<T> _pluginBoundary<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on Object catch (error, stack) {
    final failure = _expectedPluginFailure(error);
    if (failure == null || identical(failure, error)) rethrow;
    Error.throwWithStackTrace(failure, stack);
  }
}
