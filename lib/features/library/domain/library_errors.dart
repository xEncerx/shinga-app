part of 'library_models.dart';

/// Exhaustive local failures without ambiguous cancelled-after-commit outcomes.
sealed class LibraryFailure extends AppFailure {
  /// Creates a localized failure while retaining typed diagnostic context.
  const LibraryFailure({required super.code});
}

/// An operation requires an existing membership.
final class LibraryEntryMissing extends LibraryFailure {
  /// Identifies the membership that no longer exists.
  const LibraryEntryMissing(this.entryId) : super(code: 'LibraryEntryMissing');

  /// Application-owned membership identity.
  final String entryId;
}

/// A selected bookmark no longer exists.
final class LibraryBookmarkMissing extends LibraryFailure {
  /// Identifies the dictionary selection to refresh.
  const LibraryBookmarkMissing(this.bookmarkId) : super(code: 'LibraryBookmarkMissing');

  /// Missing dictionary identity.
  final String bookmarkId;
}

/// A logical source title already belongs to the library.
final class LibraryDuplicateEntry extends LibraryFailure {
  /// Identifies the existing logical binding rather than an installation handle.
  const LibraryDuplicateEntry(this.key) : super(code: 'LibraryDuplicateEntry');

  /// Occupied logical binding.
  final LibraryKey key;
}

/// A transfer destination belongs to another membership and cannot be merged.
final class LibraryTargetOccupied extends LibraryFailure {
  /// Identifies the destination requiring a caller decision.
  const LibraryTargetOccupied(this.key) : super(code: 'LibraryTargetOccupied');

  /// Occupied destination binding.
  final LibraryKey key;
}

/// A transfer's confirmed logical source no longer matches the binding.
final class LibraryOriginChanged extends LibraryFailure {
  /// Records the expected and current logical identities.
  const LibraryOriginChanged(this.expected, this.actual) : super(code: 'LibraryOriginChanged');

  /// Origin confirmed by the caller.
  final LibraryKey expected;

  /// Origin captured at operation start.
  final LibraryKey actual;
}

/// A source result became stale after membership transfer or refresh.
final class LibraryBindingChanged extends LibraryFailure {
  /// Retains both generations needed to explain a rejected publication.
  const LibraryBindingChanged(this.entryId, this.expectedRevision, this.actualRevision)
    : super(code: 'LibraryBindingChanged');

  /// Membership whose binding changed.
  final String entryId;

  /// Binding generation captured before acquisition.
  final int expectedRevision;

  /// Binding generation at publication.
  final int actualRevision;
}

/// Builtin dictionary identities cannot be removed.
final class LibraryBuiltinBookmarkProtected extends LibraryFailure {
  /// Retains the protected identity without preventing presentation edits.
  const LibraryBuiltinBookmarkProtected(this.bookmarkId)
    : super(code: 'LibraryBuiltinBookmarkProtected');

  /// Protected dictionary identity.
  final String bookmarkId;
}

/// A used custom bookmark needs an explicit replacement before deletion.
final class LibraryBookmarkReplacementRequired extends LibraryFailure {
  /// Identifies the dictionary entry whose memberships need reassignment.
  const LibraryBookmarkReplacementRequired(this.bookmarkId)
    : super(code: 'LibraryBookmarkReplacementRequired');

  /// Dictionary identity being removed.
  final String bookmarkId;
}

/// Reassignment cannot target the dictionary entry being removed.
final class LibraryBookmarkReplacementInvalid extends LibraryFailure {
  /// Identifies the invalid self-replacement.
  const LibraryBookmarkReplacementInvalid(this.bookmarkId)
    : super(code: 'LibraryBookmarkReplacementInvalid');

  /// Dictionary identity being removed and incorrectly selected as replacement.
  final String bookmarkId;
}

/// A reassignment target disappeared or does not exist.
final class LibraryBookmarkReplacementMissing extends LibraryFailure {
  /// Identifies the replacement selection to refresh.
  const LibraryBookmarkReplacementMissing(this.bookmarkId)
    : super(code: 'LibraryBookmarkReplacementMissing');

  /// Missing replacement identity.
  final String bookmarkId;
}

/// Required metadata cannot be explicitly cleared.
final class LibraryFieldRequired extends LibraryFailure {
  /// Identifies the field that must be inherited or replaced.
  const LibraryFieldRequired(this.field) : super(code: 'LibraryFieldRequired');

  /// Required field, without arbitrary rejected metadata.
  final LibraryField<Object?> field;
}

/// A provider cover must be inherited rather than stored as a user replacement.
final class LibraryCoverMustInherit extends LibraryFailure {
  /// Keeps inherited provenance distinct from portable user cover variants.
  const LibraryCoverMustInherit() : super(code: 'LibraryCoverMustInherit');
}

/// A personal chapter or volume count must be nonnegative.
final class LibraryCountInvalid extends LibraryFailure {
  /// Retains the bounded scalar and its typed field.
  const LibraryCountInvalid(this.field, this.value) : super(code: 'LibraryCountInvalid');

  /// Count field being replaced.
  final LibraryField<Object?> field;

  /// Rejected count.
  final int value;
}

/// Personal ratings must be null or an integer from one through ten.
final class LibraryRatingInvalid extends LibraryFailure {
  /// Retains the scalar needed to correct the caller's selection.
  const LibraryRatingInvalid(this.value) : super(code: 'LibraryRatingInvalid');

  /// Rejected non-null rating.
  final int value;
}

/// A cover asset has no ready persisted metadata.
final class LibraryAssetMissing extends LibraryFailure {
  /// Identifies the portable asset rather than exposing a local path.
  const LibraryAssetMissing(this.assetId) : super(code: 'LibraryAssetMissing');

  /// Missing ready asset identity.
  final String assetId;
}

/// Persisted ready metadata references missing local bytes.
final class LibraryAssetFileMissing extends LibraryFailure {
  /// Identifies the broken local asset without exposing device paths.
  const LibraryAssetFileMissing(this.assetId) : super(code: 'LibraryAssetFileMissing');

  /// Ready asset whose file is absent.
  final String assetId;
}

/// Image input is empty or exceeds the encoded-byte budget.
final class LibraryImageByteLengthInvalid extends LibraryFailure {
  /// Retains resource measurements without the image payload.
  const LibraryImageByteLengthInvalid(this.byteLength, this.maxBytes)
    : super(code: 'LibraryImageByteLengthInvalid');

  /// Measured input bytes, or the bounded read length if input grew.
  final int byteLength;

  /// Maximum accepted encoded bytes.
  final int maxBytes;
}

/// Image input does not use a supported encoded format.
final class LibraryImageFormatUnsupported extends LibraryFailure {
  /// Never retains arbitrary input bytes.
  const LibraryImageFormatUnsupported() : super(code: 'LibraryImageFormatUnsupported');
}

/// Image dimensions exceed the allocation budget or are invalid.
final class LibraryImageDimensionsInvalid extends LibraryFailure {
  /// Retains intrinsic resource measurements before pixel allocation.
  const LibraryImageDimensionsInvalid(this.width, this.height)
    : super(code: 'LibraryImageDimensionsInvalid');

  /// Intrinsic encoded width.
  final int width;

  /// Intrinsic encoded height.
  final int height;
}

/// Animated cover input is not supported.
final class LibraryImageAnimated extends LibraryFailure {
  /// Retains the frame count without decoded frames.
  const LibraryImageAnimated(this.frameCount) : super(code: 'LibraryImageAnimated');

  /// Number of encoded animation frames.
  final int frameCount;
}

/// A source failed before a new library snapshot could be published.
final class LibrarySourceFailure extends LibraryFailure {
  /// Preserves the typed source cause instead of flattening its provenance.
  const LibrarySourceFailure(this.key, this.cause) : super(code: 'LibrarySourceFailure');

  /// Logical source title being acquired.
  final LibraryKey key;

  /// Exhaustive source recovery state and diagnostic-only transport context.
  final SourceFailureReason cause;

  @override
  String get code => cause.code;

  @override
  String? get details => cause.details;
}

/// A required library acquisition is unsupported by its source.
final class LibrarySourceUnsupported extends LibraryFailure {
  /// Keeps optional source absence separate from a provider failure.
  const LibrarySourceUnsupported(this.key) : super(code: 'LibrarySourceUnsupported');

  /// Logical source title being acquired.
  final LibraryKey key;
}

/// A provider result does not match the requested logical identity or executor.
final class LibrarySourceIdentityMismatch extends LibraryFailure {
  /// Retains safe identity context without accepting the mismatched snapshot.
  const LibrarySourceIdentityMismatch(this.expected, this.actual, this.executedSource)
    : super(code: 'LibrarySourceIdentityMismatch');

  /// Requested logical binding.
  final LibraryKey expected;

  /// Identity returned by the provider.
  final SourceTitleReference actual;

  /// Actual installation attributed by execution.
  final SourceReference executedSource;
}

/// Cancellation was observed before native commit ownership was handed off.
final class LibraryCancelled extends LibraryFailure {
  /// Never represents an operation whose actual commit outcome is still pending.
  const LibraryCancelled() : super(code: 'LibraryCancelled');
}

/// Local database or filesystem work could not complete.
final class LibraryStorageFailure extends LibraryFailure {
  /// Keeps the infrastructure cause for diagnostics, never for localized text.
  const LibraryStorageFailure(this.cause) : super(code: 'LibraryStorageFailure');

  /// Original typed SQLite or filesystem exception.
  final Exception cause;
}

/// Preserves an operation failure and a separate failure while releasing resources.
final class LibraryCleanupFailure extends LibraryFailure {
  /// Retains both diagnostics without replacing the original cause.
  const LibraryCleanupFailure(this.original, this.originalStack, this.cleanup, this.cleanupStack)
    : super(code: 'LibraryStorageFailure');

  /// Original operation failure.
  final Object original;

  /// Original failure stack.
  final StackTrace originalStack;

  /// Secondary cleanup failure.
  final Object cleanup;

  /// Secondary failure stack.
  final StackTrace cleanupStack;
}

/// Supported image bytes could not be decoded.
final class LibraryImageInvalid extends LibraryFailure {
  /// Retains decoder diagnostics without exposing them in localized text.
  const LibraryImageInvalid(this.cause) : super(code: 'LibraryImageInvalid');

  /// Original image decoder exception.
  final Exception cause;
}
