/// Host-only native model accounting and generated provider contracts.
///
/// This library is not an allowed plugin-author import.
library;

export 'package:plugin_protocol/plugin_values.dart'
    show
        NativeModelValidationError,
        closedLocaleTagTypes,
        closedLocalizedTextTypes,
        registerLocaleTagGeneratedBridges,
        registerLocalizedTextGeneratedBridges;

export 'src/native_graph.dart';
export 'src/source_api_v1_limits.dart' show SourceApiV1Limits, SourceApiV1Validation;
export 'src/source_context.dart'
    show
        SourceProviderContractMethod,
        closedSourceContextTypes,
        createNativeSourceContext,
        nativeStorageBatchTooLarge,
        readNativeSourceSetting,
        recordRejectedNativeLog,
        registerSourceContextGeneratedBridges,
        sourceProviderAcceptsParams,
        sourceProviderAcceptsResult,
        sourceProviderMethods;
export 'src/source_exceptions.dart'
    show closedSourceExceptionsTypes, registerSourceExceptionsGeneratedBridges;
export 'src/source_http.dart'
    show closedSourceHttpTypes, registerSourceHttpGeneratedBridges, visitSourceHttpNativeGraph;
export 'src/source_logger.dart'
    show nativeLoggerAcceptsOuterShape, registerSourceLoggerGeneratedBridges;
export 'src/source_models.dart'
    show closedSourceModelsTypes, registerSourceModelsGeneratedBridges, sourceModelJsonFields;
export 'src/source_runtime_info.dart'
    show closedSourceRuntimeInfoTypes, registerSourceRuntimeInfoGeneratedBridges;
export 'src/source_settings_exception.dart'
    show closedSourceSettingsExceptionTypes, registerSourceSettingsExceptionGeneratedBridges;
export 'src/source_storage.dart' show registerSourceStorageGeneratedBridges;
export 'src/source_storage_exception.dart'
    show closedSourceStorageExceptionTypes, registerSourceStorageExceptionGeneratedBridges;
export 'src/storage_operation.dart'
    show
        closedStorageOperationTypes,
        registerStorageOperationGeneratedBridges,
        visitStorageOperationNativeGraph;
