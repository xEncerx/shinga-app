part of 'source_models.dart';

/// Bounded transport metadata for diagnostics, never application recovery dispatch.
final class SourceDiagnostic {
  /// Retains category as well as the untrusted provider or host diagnostic code.
  const SourceDiagnostic(this.category, this.diagnosticCode);

  /// Original transport category; callers recover using the enclosing variant.
  final PluginErrorCategory category;

  /// Diagnostic-only text, not a host instruction or a user-facing message.
  final String diagnosticCode;
}

/// Exhaustive application recovery states without interpreted exceptions or stacks.
sealed class SourceFailureReason extends AppFailure {
  /// Allows local failures without inventing transport metadata.
  const SourceFailureReason({required super.code, this.diagnostic});

  /// Original bounded diagnostic, when the failure crossed the transport boundary.
  final SourceDiagnostic? diagnostic;
}

/// No current installation exists for a logical source.
final class SourceMissing extends SourceFailureReason {
  /// Allows installation or local-only recovery.
  const SourceMissing() : super(code: 'SourceMissing');
}

/// The owning application has stopped accepting source operations.
final class SourceClosed extends SourceFailureReason {
  /// Requires a new application lifetime rather than retrying this owner.
  const SourceClosed() : super(code: 'SourceClosed');
}

/// The user disabled this source.
final class SourceDisabled extends SourceFailureReason {
  /// Requires explicit enablement before execution.
  const SourceDisabled() : super(code: 'SourceDisabled');
}

/// Required settings or secrets are absent.
final class SourceConfigurationRequired extends SourceFailureReason {
  /// May retain a runtime admission diagnostic without exposing setting values.
  const SourceConfigurationRequired({super.diagnostic})
    : super(code: 'SourceConfigurationRequired');
}

/// The installed artifact is incompatible with the compiled host profile.
final class SourceIncompatible extends SourceFailureReason {
  /// Requires installation repair rather than provider execution.
  const SourceIncompatible() : super(code: 'SourceIncompatible');
}

/// A concrete executable handle no longer names the current installation.
final class SourceStaleInstallation extends SourceFailureReason {
  /// Requires resolving the current installation rather than reusing this handle.
  const SourceStaleInstallation() : super(code: 'SourceStaleInstallation');
}

/// A search flow lost its source binding and cannot keep its continuation.
final class SourceChanged extends SourceFailureReason {
  /// Requires a new flow under the current environment.
  const SourceChanged() : super(code: 'SourceChanged');
}

/// The execution owner was retired while an operation was being admitted.
final class SourceExecutionStopped extends SourceFailureReason {
  /// Retains the host denial without claiming that a provider failed.
  const SourceExecutionStopped({super.diagnostic}) : super(code: 'SourceExecutionStopped');
}

/// The caller or trusted host cancelled execution.
final class SourceCancelled extends SourceFailureReason {
  /// Does not infer cancellation from provider diagnostic spelling.
  const SourceCancelled({super.diagnostic}) : super(code: 'SourceCancelled');
}

/// A trusted execution deadline expired.
final class SourceTimedOut extends SourceFailureReason {
  /// Does not infer deadlines from provider diagnostic spelling.
  const SourceTimedOut({super.diagnostic}) : super(code: 'SourceTimedOut');
}

/// A trusted runtime resource budget was exhausted.
final class SourceResourceLimited extends SourceFailureReason {
  /// Retains the particular bounded resource diagnostic.
  const SourceResourceLimited({super.diagnostic}) : super(code: 'SourceResourceLimited');
}

/// The host rejected admission or a capability operation.
final class SourceHostDenied extends SourceFailureReason {
  /// Keeps an unknown host diagnostic without inventing a more specific recovery.
  const SourceHostDenied({super.diagnostic}) : super(code: 'SourceHostDenied');
}

/// A transport or result violated the frozen protocol contract.
final class SourceProtocolFailure extends SourceFailureReason {
  /// Keeps the original category and bounded diagnostic.
  const SourceProtocolFailure({super.diagnostic}) : super(code: 'SourceProtocolFailure');
}

/// The execution engine failed outside provider-controlled behavior.
final class SourceEngineFailure extends SourceFailureReason {
  /// Does not retain an engine exception or stack.
  const SourceEngineFailure({super.diagnostic}) : super(code: 'SourceEngineFailure');
}

/// A provider failed without declaring a recognized source recovery state.
final class SourceProviderFailure extends SourceFailureReason {
  /// Unknown codes remain diagnostic-only, including host-looking strings.
  const SourceProviderFailure({super.diagnostic}) : super(code: 'SourceProviderFailure');
}

/// The provider reports that the requested resource does not exist.
final class SourceNotFound extends SourceFailureReason {
  /// Distinguishes provider absence from a missing installed source.
  const SourceNotFound({super.diagnostic}) : super(code: 'SourceNotFound');
}

/// The provider rejected the request semantically.
final class SourceRequestRejected extends SourceFailureReason {
  /// Distinguishes provider rejection from host selection validation.
  const SourceRequestRejected({super.diagnostic}) : super(code: 'SourceRequestRejected');
}

/// The provider is temporarily unavailable.
final class SourceTemporarilyUnavailable extends SourceFailureReason {
  /// Allows an eventual provider retry without claiming host unavailability.
  const SourceTemporarilyUnavailable({super.diagnostic})
    : super(code: 'SourceTemporarilyUnavailable');
}

/// The provider reports a rate limit.
final class SourceRateLimited extends SourceFailureReason {
  /// Preserves provider rate-limit semantics without inventing a retry deadline.
  const SourceRateLimited({super.diagnostic}) : super(code: 'SourceRateLimited');
}

/// Application decoding rejected a successful transport result.
final class SourceInvalidResult extends SourceFailureReason {
  /// Never carries the rejected provider payload.
  const SourceInvalidResult() : super(code: 'SourceInvalidResult');
}

/// Caller search input cannot be encoded as a supported request.
final class SearchInputInvalid extends SourceFailureReason {
  /// Rejects input before executing the provider.
  const SearchInputInvalid() : super(code: 'SearchInputInvalid');
}

/// A local search cannot acquire its required schema.
final class SearchSchemaUnsupported extends SourceFailureReason {
  /// Keeps schema absence distinct from invalid selections.
  const SearchSchemaUnsupported() : super(code: 'SearchSchemaUnsupported');
}

/// The requested search operation is unsupported by the provider.
final class SearchUnsupported extends SourceFailureReason {
  /// Keeps an unsuccessful search flow distinct from an empty successful page.
  const SearchUnsupported() : super(code: 'SearchUnsupported');
}

/// The provider cannot supply title details.
final class SourceTitleUnsupported extends SourceFailureReason {
  /// Keeps unsupported distinct from missing or failed title details.
  const SourceTitleUnsupported() : super(code: 'SourceTitleUnsupported');
}

/// Active caller selections do not match the actual admitted schema.
final class SearchSelectionRejected extends SourceFailureReason {
  /// Preserves the typed cause and its schema-local identities.
  const SearchSelectionRejected(this.cause) : super(code: 'SearchSelectionRejected');

  /// Specific correction needed by the caller.
  final SearchSelectionFailure cause;

  @override
  String get code => cause.code;
}

/// Exhaustive selection corrections independent of interpreted SDK models.
sealed class SearchSelectionFailure extends AppFailure {
  /// Creates a bounded, identity-only selection failure.
  const SearchSelectionFailure({required super.code});
}

/// A selected field is absent from the current schema.
final class SearchUnknownField extends SearchSelectionFailure {
  /// Identifies the stale selection to remove.
  const SearchUnknownField(this.fieldId) : super(code: 'SearchUnknownField');

  /// Schema-local selected field.
  final String fieldId;
}

/// A selected value uses a variant incompatible with its field.
final class SearchWrongValueType extends SearchSelectionFailure {
  /// Identifies the field whose editor must change value type.
  const SearchWrongValueType(this.fieldId) : super(code: 'SearchWrongValueType');

  /// Schema-local selected field.
  final String fieldId;
}

/// A numeric or range selection exceeds declared bounds.
final class SearchValueOutOfBounds extends SearchSelectionFailure {
  /// Identifies the field without retaining arbitrary rejected values.
  const SearchValueOutOfBounds(this.fieldId) : super(code: 'SearchValueOutOfBounds');

  /// Schema-local selected field.
  final String fieldId;
}

/// A text selection exceeds the semantic request budget.
final class SearchTextTooLong extends SearchSelectionFailure {
  /// Identifies the field without retaining the caller's text.
  const SearchTextTooLong(this.fieldId) : super(code: 'SearchTextTooLong');

  /// Schema-local selected field.
  final String fieldId;
}

/// A selected option is absent from its current field.
final class SearchUnknownOption extends SearchSelectionFailure {
  /// Retains both identities needed to correct this selection.
  const SearchUnknownOption(this.fieldId, this.optionId) : super(code: 'SearchUnknownOption');

  /// Schema-local selected field.
  final String fieldId;

  /// Field-local selected option.
  final String optionId;
}

/// Negative selections are disabled for this field.
final class SearchExclusionDisabled extends SearchSelectionFailure {
  /// Identifies the field whose excluded set must be cleared.
  const SearchExclusionDisabled(this.fieldId) : super(code: 'SearchExclusionDisabled');

  /// Schema-local selected field.
  final String fieldId;
}

/// The field does not support the requested positive matching mode.
final class SearchPositiveModeUnsupported extends SearchSelectionFailure {
  /// Identifies the field needing a supported mode.
  const SearchPositiveModeUnsupported(this.fieldId) : super(code: 'SearchPositiveModeUnsupported');

  /// Schema-local selected field.
  final String fieldId;
}

/// A selected sort is absent from the current schema.
final class SearchUnknownSort extends SearchSelectionFailure {
  /// Identifies the stale sort to remove.
  const SearchUnknownSort(this.sortId) : super(code: 'SearchUnknownSort');

  /// Schema-local selected sort.
  final String sortId;
}

/// The current sort does not allow the requested direction.
final class SearchDirectionUnsupported extends SearchSelectionFailure {
  /// Identifies the sort needing a supported direction.
  const SearchDirectionUnsupported(this.sortId) : super(code: 'SearchDirectionUnsupported');

  /// Schema-local selected sort.
  final String sortId;
}
