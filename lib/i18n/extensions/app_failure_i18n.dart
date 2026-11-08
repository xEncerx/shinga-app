import 'package:shinga/domain/failures/app_failure.dart';
import 'package:shinga/domain/failures/failure_message.dart';
import 'package:shinga/i18n/strings.g.dart';

/// Extension that maps an [AppFailure] to a localised [FailureMessage].
///
/// Uses the global [t] variable so it reads the current locale at call time.
/// Call this inside a widget's build method or a BLoC state consumer.
///
/// Example:
/// ```dart
/// final message = failure.toMessage();
/// showErrorDialog(title: message.title, body: message.description);
/// ```
extension AppFailureI18n on AppFailure {
  /// Returns a localized [FailureMessage] for this failure.
  FailureMessage toMessage() {
    final failures = t.failures;

    return switch (code) {
      'SourceMissing' => FailureMessage(
        title: failures.sourceMissing.title,
        description: failures.sourceMissing.description,
      ),
      'SourceClosed' => FailureMessage(
        title: failures.sourceClosed.title,
        description: failures.sourceClosed.description,
      ),
      'SourceDisabled' => FailureMessage(
        title: failures.sourceDisabled.title,
        description: failures.sourceDisabled.description,
      ),
      'SourceConfigurationRequired' => FailureMessage(
        title: failures.sourceConfigurationRequired.title,
        description: failures.sourceConfigurationRequired.description,
      ),
      'SourceIncompatible' => FailureMessage(
        title: failures.sourceIncompatible.title,
        description: failures.sourceIncompatible.description,
      ),
      'SourceStaleInstallation' || 'SourceChanged' || 'SourceExecutionStopped' => FailureMessage(
        title: failures.sourceChanged.title,
        description: failures.sourceChanged.description,
      ),
      'SourceCancelled' || 'PluginPreparationCancelled' || 'LibraryCancelled' => FailureMessage(
        title: failures.operationCancelled.title,
        description: failures.operationCancelled.description,
      ),
      'SourceTimedOut' => FailureMessage(
        title: failures.sourceTimedOut.title,
        description: failures.sourceTimedOut.description,
      ),
      'SourceResourceLimited' => FailureMessage(
        title: failures.sourceResourceLimited.title,
        description: failures.sourceResourceLimited.description,
      ),
      'SourceHostDenied' => FailureMessage(
        title: failures.sourceHostDenied.title,
        description: failures.sourceHostDenied.description,
      ),
      'SourceProtocolFailure' || 'SourceInvalidResult' => FailureMessage(
        title: failures.sourceInvalidResult.title,
        description: failures.sourceInvalidResult.description,
      ),
      'SourceEngineFailure' || 'SourceProviderFailure' => FailureMessage(
        title: failures.sourceFailed.title,
        description: failures.sourceFailed.description,
      ),
      'SourceNotFound' => FailureMessage(
        title: failures.sourceNotFound.title,
        description: failures.sourceNotFound.description,
      ),
      'SourceRequestRejected' => FailureMessage(
        title: failures.sourceRequestRejected.title,
        description: failures.sourceRequestRejected.description,
      ),
      'SourceTemporarilyUnavailable' => FailureMessage(
        title: failures.sourceUnavailable.title,
        description: failures.sourceUnavailable.description,
      ),
      'SourceRateLimited' => FailureMessage(
        title: failures.sourceRateLimited.title,
        description: failures.sourceRateLimited.description,
      ),
      'SourceTitleUnsupported' ||
      'SearchSchemaUnsupported' ||
      'SearchUnsupported' ||
      'PluginEditorUnsupported' ||
      'LibrarySourceUnsupported' => FailureMessage(
        title: failures.sourceUnsupported.title,
        description: failures.sourceUnsupported.description,
      ),
      'SearchInputInvalid' => FailureMessage(
        title: failures.searchInputInvalid.title,
        description: failures.searchInputInvalid.description,
      ),
      'SearchUnknownField' => FailureMessage(
        title: failures.searchUnknownField.title,
        description: failures.searchUnknownField.description,
      ),
      'SearchWrongValueType' => FailureMessage(
        title: failures.searchWrongValueType.title,
        description: failures.searchWrongValueType.description,
      ),
      'SearchValueOutOfBounds' => FailureMessage(
        title: failures.searchValueOutOfBounds.title,
        description: failures.searchValueOutOfBounds.description,
      ),
      'SearchTextTooLong' => FailureMessage(
        title: failures.searchTextTooLong.title,
        description: failures.searchTextTooLong.description,
      ),
      'SearchUnknownOption' => FailureMessage(
        title: failures.searchUnknownOption.title,
        description: failures.searchUnknownOption.description,
      ),
      'SearchExclusionDisabled' => FailureMessage(
        title: failures.searchExclusionDisabled.title,
        description: failures.searchExclusionDisabled.description,
      ),
      'SearchPositiveModeUnsupported' => FailureMessage(
        title: failures.searchPositiveModeUnsupported.title,
        description: failures.searchPositiveModeUnsupported.description,
      ),
      'SearchUnknownSort' => FailureMessage(
        title: failures.searchUnknownSort.title,
        description: failures.searchUnknownSort.description,
      ),
      'SearchDirectionUnsupported' => FailureMessage(
        title: failures.searchDirectionUnsupported.title,
        description: failures.searchDirectionUnsupported.description,
      ),
      'PluginManifestRejected' => FailureMessage(
        title: failures.pluginManifestRejected.title,
        description: failures.pluginManifestRejected.description,
      ),
      'PluginContentRejected' => FailureMessage(
        title: failures.pluginContentRejected.title,
        description: failures.pluginContentRejected.description,
      ),
      'PluginSignatureRejected' => FailureMessage(
        title: failures.pluginSignatureRejected.title,
        description: failures.pluginSignatureRejected.description,
      ),
      'PluginInstallationSnapshotInvalid' => FailureMessage(
        title: failures.pluginInstallationInvalid.title,
        description: failures.pluginInstallationInvalid.description,
      ),
      'PluginProjectTooLarge' => FailureMessage(
        title: failures.pluginProjectTooLarge.title,
        description: failures.pluginProjectTooLarge.description,
      ),
      'PluginTemplateUnavailable' || 'PluginTemplateDownloadFailed' => FailureMessage(
        title: failures.pluginTemplateUnavailable.title,
        description: failures.pluginTemplateUnavailable.description,
      ),
      'PluginTemplateWrapperInvalid' => FailureMessage(
        title: failures.pluginTemplateInvalid.title,
        description: failures.pluginTemplateInvalid.description,
      ),
      'PluginEditorSearchStale' => FailureMessage(
        title: failures.pluginEditorSearchStale.title,
        description: failures.pluginEditorSearchStale.description,
      ),
      'PluginSettingsRevisionConflict' => FailureMessage(
        title: failures.pluginSettingsConflict.title,
        description: failures.pluginSettingsConflict.description,
      ),
      'PluginSettingsRejected' => FailureMessage(
        title: failures.pluginSettingsRejected.title,
        description: failures.pluginSettingsRejected.description,
      ),
      'PluginSecretKeyUnavailable' => FailureMessage(
        title: failures.pluginSecretKeyUnavailable.title,
        description: failures.pluginSecretKeyUnavailable.description,
      ),
      'PluginPersistenceUnavailable' => FailureMessage(
        title: failures.pluginPersistenceUnavailable.title,
        description: failures.pluginPersistenceUnavailable.description,
      ),
      'PluginInstallDecisionStale' => FailureMessage(
        title: failures.pluginInstallDecisionStale.title,
        description: failures.pluginInstallDecisionStale.description,
      ),
      'PluginInstallConfirmationRequired' => FailureMessage(
        title: failures.pluginInstallConfirmationRequired.title,
        description: failures.pluginInstallConfirmationRequired.description,
      ),
      'PluginPermissionRejected' => FailureMessage(
        title: failures.pluginPermissionRejected.title,
        description: failures.pluginPermissionRejected.description,
      ),
      'PluginOperationFailed' || 'PluginEditorUnexpectedFailure' => FailureMessage(
        title: failures.pluginOperationFailed.title,
        description: failures.pluginOperationFailed.description,
      ),
      'PluginArchivePasswordRequired' => FailureMessage(
        title: failures.pluginArchivePasswordRequired.title,
        description: failures.pluginArchivePasswordRequired.description,
      ),
      'PluginArchiveDecryptionFailed' => FailureMessage(
        title: failures.pluginArchiveDecryptionFailed.title,
        description: failures.pluginArchiveDecryptionFailed.description,
      ),
      'PluginArchiveCorrupt' => FailureMessage(
        title: failures.pluginArchiveCorrupt.title,
        description: failures.pluginArchiveCorrupt.description,
      ),
      'PluginArchiveUnsupported' => FailureMessage(
        title: failures.pluginArchiveUnsupported.title,
        description: failures.pluginArchiveUnsupported.description,
      ),
      'PluginArchiveUnsafe' => FailureMessage(
        title: failures.pluginArchiveUnsafe.title,
        description: failures.pluginArchiveUnsafe.description,
      ),
      'PluginArchiveTooLarge' => FailureMessage(
        title: failures.pluginArchiveTooLarge.title,
        description: failures.pluginArchiveTooLarge.description,
      ),
      'PluginPackageReadRejected' => FailureMessage(
        title: failures.pluginPackageReadRejected.title,
        description: failures.pluginPackageReadRejected.description,
      ),
      'LibraryEntryMissing' => FailureMessage(
        title: failures.libraryEntryMissing.title,
        description: failures.libraryEntryMissing.description,
      ),
      'LibraryBookmarkMissing' || 'LibraryBookmarkReplacementMissing' => FailureMessage(
        title: failures.libraryBookmarkMissing.title,
        description: failures.libraryBookmarkMissing.description,
      ),
      'LibraryDuplicateEntry' => FailureMessage(
        title: failures.libraryDuplicateEntry.title,
        description: failures.libraryDuplicateEntry.description,
      ),
      'LibraryTargetOccupied' => FailureMessage(
        title: failures.libraryTargetOccupied.title,
        description: failures.libraryTargetOccupied.description,
      ),
      'LibraryBindingChanged' => FailureMessage(
        title: failures.libraryBindingChanged.title,
        description: failures.libraryBindingChanged.description,
      ),
      'LibraryBuiltinBookmarkProtected' => FailureMessage(
        title: failures.libraryBuiltinBookmarkProtected.title,
        description: failures.libraryBuiltinBookmarkProtected.description,
      ),
      'LibraryBookmarkReplacementRequired' => FailureMessage(
        title: failures.libraryBookmarkReplacementRequired.title,
        description: failures.libraryBookmarkReplacementRequired.description,
      ),
      'LibraryBookmarkReplacementInvalid' => FailureMessage(
        title: failures.libraryBookmarkReplacementInvalid.title,
        description: failures.libraryBookmarkReplacementInvalid.description,
      ),
      'LibraryFieldRequired' => FailureMessage(
        title: failures.libraryFieldRequired.title,
        description: failures.libraryFieldRequired.description,
      ),
      'LibraryCoverMustInherit' => FailureMessage(
        title: failures.libraryCoverMustInherit.title,
        description: failures.libraryCoverMustInherit.description,
      ),
      'LibraryCountInvalid' => FailureMessage(
        title: failures.libraryCountInvalid.title,
        description: failures.libraryCountInvalid.description,
      ),
      'LibraryRatingInvalid' => FailureMessage(
        title: failures.libraryRatingInvalid.title,
        description: failures.libraryRatingInvalid.description,
      ),
      'LibraryAssetMissing' || 'LibraryAssetFileMissing' => FailureMessage(
        title: failures.libraryAssetMissing.title,
        description: failures.libraryAssetMissing.description,
      ),
      'LibraryImageByteLengthInvalid' => FailureMessage(
        title: failures.libraryImageByteLengthInvalid.title,
        description: failures.libraryImageByteLengthInvalid.description,
      ),
      'LibraryImageFormatUnsupported' => FailureMessage(
        title: failures.libraryImageFormatUnsupported.title,
        description: failures.libraryImageFormatUnsupported.description,
      ),
      'LibraryImageDimensionsInvalid' => FailureMessage(
        title: failures.libraryImageDimensionsInvalid.title,
        description: failures.libraryImageDimensionsInvalid.description,
      ),
      'LibraryImageAnimated' => FailureMessage(
        title: failures.libraryImageAnimated.title,
        description: failures.libraryImageAnimated.description,
      ),
      'LibrarySourceIdentityMismatch' => FailureMessage(
        title: failures.librarySourceIdentityMismatch.title,
        description: failures.librarySourceIdentityMismatch.description,
      ),
      'LibraryStorageFailure' => FailureMessage(
        title: failures.libraryStorageFailure.title,
        description: failures.libraryStorageFailure.description,
      ),
      'LibraryImageInvalid' => FailureMessage(
        title: failures.libraryImageInvalid.title,
        description: failures.libraryImageInvalid.description,
      ),
      // Network
      'ConnectionTimeout' => FailureMessage(
        title: failures.connectionTimeout.title,
        description: failures.connectionTimeout.description,
      ),
      'NoInternet' => FailureMessage(
        title: failures.noInternet.title,
        description: failures.noInternet.description,
      ),
      'UnknownNetworkError' => FailureMessage(
        title: failures.unknownNetworkError.title,
        description: failures.unknownNetworkError.description,
      ),
      'ServerError' || 'InternalServerError' => FailureMessage(
        title: failures.serverError.title,
        description: failures.serverError.description,
      ),
      'Unauthorized' => FailureMessage(
        title: failures.unauthorized.title,
        description: failures.unauthorized.description,
      ),
      'Forbidden' => FailureMessage(
        title: failures.forbidden.title,
        description: failures.forbidden.description,
      ),
      'NotFound' => FailureMessage(
        title: failures.notFound.title,
        description: failures.notFound.description,
      ),
      'RateLimit' => FailureMessage(
        title: failures.rateLimit.title,
        description: failures.rateLimit.description,
      ),
      // Auth
      'MissingCredentials' => FailureMessage(
        title: failures.missingCredentials.title,
        description: failures.missingCredentials.description,
      ),
      'InvalidCredentials' => FailureMessage(
        title: failures.invalidCredentials.title,
        description: failures.invalidCredentials.description,
      ),
      'InvalidTokenCredentials' => FailureMessage(
        title: failures.invalidTokenCredentials.title,
        description: failures.invalidTokenCredentials.description,
      ),
      // Verification
      'VerificationCodeNotFound' => FailureMessage(
        title: failures.verificationCodeNotFound.title,
        description: failures.verificationCodeNotFound.description,
      ),
      'InvalidVerificationCode' => FailureMessage(
        title: failures.invalidVerificationCode.title,
        description: failures.invalidVerificationCode.description,
      ),
      // Resource
      'TitleNotFound' => FailureMessage(
        title: failures.titleNotFound.title,
        description: failures.titleNotFound.description,
      ),
      'UserNotFound' => FailureMessage(
        title: failures.userNotFound.title,
        description: failures.userNotFound.description,
      ),
      'UserTitleNotFound' => FailureMessage(
        title: failures.userTitleNotFound.title,
        description: failures.userTitleNotFound.description,
      ),
      // Conflict
      'UserAlreadyExists' => FailureMessage(
        title: failures.userAlreadyExists.title,
        description: failures.userAlreadyExists.description,
      ),
      'UserTitleAlreadyExists' => FailureMessage(
        title: failures.userTitleAlreadyExists.title,
        description: failures.userTitleAlreadyExists.description,
      ),
      // Validation
      'ValidationError' => FailureMessage(
        title: failures.validationError.title,
        description: failures.validationError.description,
      ),
      'StorageReadFailure' => FailureMessage(
        title: failures.storageReadError.title,
        description: failures.storageReadError.description,
      ),
      'StorageWriteFailure' => FailureMessage(
        title: failures.storageWriteError.title,
        description: failures.storageWriteError.description,
      ),
      'StorageDeleteFailure' => FailureMessage(
        title: failures.storageDeleteError.title,
        description: failures.storageDeleteError.description,
      ),
      'UnknownStorageFailure' => FailureMessage(
        title: failures.storageUnknownError.title,
        description: failures.storageUnknownError.description,
      ),
      'FilterFetchFailure' => FailureMessage(
        title: failures.filterFetchFailure.title,
        description: failures.filterFetchFailure.description,
      ),
      'CacheRestoreFailure' => FailureMessage(
        title: failures.cacheRestoreFailure.title,
        description: failures.cacheRestoreFailure.description,
      ),
      'EngineBuildFailure' => FailureMessage(
        title: failures.engineBuildFailure.title,
        description: failures.engineBuildFailure.description,
      ),
      'EngineInitFailure' => FailureMessage(
        title: failures.engineInitFailure.title,
        description: failures.engineInitFailure.description,
      ),
      'WebViewIsolateCrashFailure' => FailureMessage(
        title: failures.webViewIsolateCrashFailure.title,
        description: failures.webViewIsolateCrashFailure.description,
      ),
      _ => FailureMessage(
        title: failures.unknown.title,
        description: failures.unknown.description,
      ),
    };
  }
}
