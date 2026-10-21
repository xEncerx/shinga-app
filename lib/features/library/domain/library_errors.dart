part of 'package:shinga/features/library/domain/library_models.dart';

/// Exhaustive local failures without ambiguous cancelled-after-commit outcomes.
sealed class LibraryException implements Exception {
  /// Creates a safe application failure rather than retaining a raw exception.
  const LibraryException();
}

/// An operation requires an existing membership.
final class LibraryEntryMissing extends LibraryException {
  /// Identifies the membership that no longer exists.
  const LibraryEntryMissing(this.entryId);

  /// Application-owned membership identity.
  final String entryId;
}

/// A selected bookmark no longer exists.
final class LibraryBookmarkMissing extends LibraryException {
  /// Identifies the dictionary selection to refresh.
  const LibraryBookmarkMissing(this.bookmarkId);

  /// Missing dictionary identity.
  final String bookmarkId;
}

/// A logical source title already belongs to the library.
final class LibraryDuplicateEntry extends LibraryException {
  /// Identifies the existing logical binding rather than an installation handle.
  const LibraryDuplicateEntry(this.key);

  /// Occupied logical binding.
  final LibraryKey key;
}

/// A transfer destination belongs to another membership and cannot be merged.
final class LibraryTargetOccupied extends LibraryException {
  /// Identifies the destination requiring a caller decision.
  const LibraryTargetOccupied(this.key);

  /// Occupied destination binding.
  final LibraryKey key;
}

/// A source result became stale after membership transfer or refresh.
final class LibraryBindingChanged extends LibraryException {
  /// Retains both generations needed to explain a rejected publication.
  const LibraryBindingChanged(this.entryId, this.expectedRevision, this.actualRevision);

  /// Membership whose binding changed.
  final String entryId;

  /// Binding generation captured before acquisition.
  final int expectedRevision;

  /// Binding generation at publication.
  final int actualRevision;
}

/// Builtin dictionary identities cannot be removed.
final class LibraryBuiltinBookmarkProtected extends LibraryException {
  /// Retains the protected identity without preventing presentation edits.
  const LibraryBuiltinBookmarkProtected(this.bookmarkId);

  /// Protected dictionary identity.
  final String bookmarkId;
}

/// A used custom bookmark needs an explicit replacement before deletion.
final class LibraryBookmarkReplacementRequired extends LibraryException {
  /// Identifies the dictionary entry whose memberships need reassignment.
  const LibraryBookmarkReplacementRequired(this.bookmarkId);

  /// Dictionary identity being removed.
  final String bookmarkId;
}

/// Reassignment cannot target the dictionary entry being removed.
final class LibraryBookmarkReplacementInvalid extends LibraryException {
  /// Identifies the invalid self-replacement.
  const LibraryBookmarkReplacementInvalid(this.bookmarkId);

  /// Dictionary identity being removed and incorrectly selected as replacement.
  final String bookmarkId;
}

/// A reassignment target disappeared or does not exist.
final class LibraryBookmarkReplacementMissing extends LibraryException {
  /// Identifies the replacement selection to refresh.
  const LibraryBookmarkReplacementMissing(this.bookmarkId);

  /// Missing replacement identity.
  final String bookmarkId;
}

/// Required metadata cannot be explicitly cleared.
final class LibraryFieldRequired extends LibraryException {
  /// Identifies the field that must be inherited or replaced.
  const LibraryFieldRequired(this.field);

  /// Required field, without arbitrary rejected metadata.
  final LibraryField<Object?> field;
}

/// A provider cover must be inherited rather than stored as a user replacement.
final class LibraryCoverMustInherit extends LibraryException {
  /// Keeps inherited provenance distinct from portable user cover variants.
  const LibraryCoverMustInherit();
}

/// A personal chapter or volume count must be nonnegative.
final class LibraryCountInvalid extends LibraryException {
  /// Retains the bounded scalar and its typed field.
  const LibraryCountInvalid(this.field, this.value);

  /// Count field being replaced.
  final LibraryField<Object?> field;

  /// Rejected count.
  final int value;
}

/// Personal ratings must be null or an integer from one through ten.
final class LibraryRatingInvalid extends LibraryException {
  /// Retains the scalar needed to correct the caller's selection.
  const LibraryRatingInvalid(this.value);

  /// Rejected non-null rating.
  final int value;
}

/// A cover asset has no ready persisted metadata.
final class LibraryAssetMissing extends LibraryException {
  /// Identifies the portable asset rather than exposing a local path.
  const LibraryAssetMissing(this.assetId);

  /// Missing ready asset identity.
  final String assetId;
}

/// Persisted ready metadata references missing local bytes.
final class LibraryAssetFileMissing extends LibraryException {
  /// Identifies the broken local asset without exposing device paths.
  const LibraryAssetFileMissing(this.assetId);

  /// Ready asset whose file is absent.
  final String assetId;
}

/// Image input is empty or exceeds the encoded-byte budget.
final class LibraryImageByteLengthInvalid extends LibraryException {
  /// Retains resource measurements without the image payload.
  const LibraryImageByteLengthInvalid(this.byteLength, this.maxBytes);

  /// Measured input bytes, or the bounded read length if input grew.
  final int byteLength;

  /// Maximum accepted encoded bytes.
  final int maxBytes;
}

/// Image input does not use a supported encoded format.
final class LibraryImageFormatUnsupported extends LibraryException {
  /// Never retains arbitrary input bytes.
  const LibraryImageFormatUnsupported();
}

/// Image dimensions exceed the allocation budget or are invalid.
final class LibraryImageDimensionsInvalid extends LibraryException {
  /// Retains intrinsic resource measurements before pixel allocation.
  const LibraryImageDimensionsInvalid(this.width, this.height);

  /// Intrinsic encoded width.
  final int width;

  /// Intrinsic encoded height.
  final int height;
}

/// Animated cover input is not supported.
final class LibraryImageAnimated extends LibraryException {
  /// Retains the frame count without decoded frames.
  const LibraryImageAnimated(this.frameCount);

  /// Number of encoded animation frames.
  final int frameCount;
}

/// A source failed before a new library snapshot could be published.
final class LibrarySourceFailure extends LibraryException {
  /// Preserves the typed source cause instead of flattening its provenance.
  const LibrarySourceFailure(this.key, this.cause);

  /// Logical source title being acquired.
  final LibraryKey key;

  /// Exhaustive source recovery state and diagnostic-only transport context.
  final SourceFailureReason cause;
}

/// A required library acquisition is unsupported by its source.
final class LibrarySourceUnsupported extends LibraryException {
  /// Keeps optional source absence separate from a provider failure.
  const LibrarySourceUnsupported(this.key);

  /// Logical source title being acquired.
  final LibraryKey key;
}

/// A provider result does not match the requested logical identity or executor.
final class LibrarySourceIdentityMismatch extends LibraryException {
  /// Retains safe identity context without accepting the mismatched snapshot.
  const LibrarySourceIdentityMismatch(this.expected, this.actual, this.executedSource);

  /// Requested logical binding.
  final LibraryKey expected;

  /// Identity returned by the provider.
  final SourceTitleReference actual;

  /// Actual installation attributed by execution.
  final SourceReference executedSource;
}

/// Cancellation was observed before native commit ownership was handed off.
final class LibraryCancelled extends LibraryException {
  /// Never represents an operation whose actual commit outcome is still pending.
  const LibraryCancelled();
}
