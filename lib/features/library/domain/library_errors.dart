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

/// Safe application category for local validation, publication and storage failures.
final class LibraryOperationFailure extends LibraryFailure {
  /// Classifies the operational outcome without exposing private diagnostics.
  const LibraryOperationFailure(String code) : super(code: code);
}

/// Maps expected store failures at the presentation boundary.
AppFailure libraryFailure(Object error) => switch (error) {
  AppFailure() => error,
  WriteFailure.stale => const LibraryOperationFailure('LibraryBindingChanged'),
  WriteFailure.occupied => const LibraryOperationFailure('LibraryTargetOccupied'),
  WriteFailure.bookmarkMissing => const LibraryOperationFailure('LibraryBookmarkMissing'),
  WriteFailure.protectedBookmark => const LibraryOperationFailure(
    'LibraryBuiltinBookmarkProtected',
  ),
  WriteFailure.replacementRequired => const LibraryOperationFailure(
    'LibraryBookmarkReplacementRequired',
  ),
  WriteFailure.busy => const LibraryOperationFailure('LibraryBusy'),
  WriteFailure.closed => const LibraryOperationFailure('LibraryCancelled'),
  WriteFailure.clockExhausted ||
  WriteFailure.positionsExhausted => const LibraryOperationFailure('LibraryStorageFailure'),
  LibraryStorageFailure(:final committed) => LibraryOperationFailure(
    committed ? 'LibraryCommitted' : 'LibraryStorageFailure',
  ),
  FormatException() => const LibraryOperationFailure('LibraryInvalid'),
  _ => const UnknownFailure(),
};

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
  final SourceKey key;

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
  final SourceKey key;
}

/// A provider result does not match the requested logical identity or executor.
final class LibrarySourceIdentityMismatch extends LibraryFailure {
  /// Retains safe identity context without accepting the mismatched snapshot.
  const LibrarySourceIdentityMismatch(this.expected, this.actual, this.executedSource)
    : super(code: 'LibrarySourceIdentityMismatch');

  /// Requested logical binding.
  final SourceKey expected;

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

/// Supported image bytes could not be decoded.
final class LibraryImageInvalid extends LibraryFailure {
  /// Retains decoder diagnostics without exposing them in localized text.
  const LibraryImageInvalid(this.cause) : super(code: 'LibraryImageInvalid');

  /// Original image decoder exception.
  final Exception cause;
}
