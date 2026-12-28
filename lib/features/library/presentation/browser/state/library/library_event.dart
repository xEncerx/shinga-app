part of 'library_controller.dart';

/// Base class for all library events.
sealed class LibraryEvent extends Equatable {
  /// Creates a [LibraryEvent].
  const LibraryEvent();

  @override
  List<Object?> get props => const [];
}

/// Starts dictionary and native invalidation subscriptions once.
final class LibraryStarted extends LibraryEvent {
  /// Keeps construction free of implicit title reads.
  const LibraryStarted();
}

/// Selects the only bookmark allowed to initiate title reads.
final class LibraryBookmarkSelected extends LibraryEvent {
  /// Identifies the persisted bookmark rather than its changing strip index.
  const LibraryBookmarkSelected(this.bookmarkId);

  /// Destination bookmark UUID.
  final String bookmarkId;

  @override
  List<Object?> get props => [bookmarkId];
}

/// Replaces pending search input after the shared 400 ms debounce.
final class LibrarySearchChanged extends LibraryEvent {
  /// Accepts raw input; normalization belongs to the intent owner.
  const LibrarySearchChanged(this.text);

  /// Literal all-language name search.
  final String text;

  @override
  List<Object?> get props => [text];
}

/// Changes the global database ordering.
final class LibrarySortChanged extends LibraryEvent {
  /// Equivalent value selections do not reread.
  const LibrarySortChanged(this.sort);

  /// Applied field and direction.
  final LibrarySort sort;

  @override
  List<Object?> get props => [sort];
}

/// Aligns displayed-title SQL ordering with the application locale.
final class LibraryLocaleChanged extends LibraryEvent {
  /// Equivalent locale selections do not reread.
  const LibraryLocaleChanged(this.locale);

  /// Display locale used by localized-title fallback.
  final String locale;

  @override
  List<Object?> get props => [locale];
}

/// Requests one coherent prefix expansion with operation-local acknowledgement.
final class LibraryNextPageRequested extends LibraryEvent {
  /// Completes [done] after terminal publication or explicit rejection/cancellation.
  ///
  /// Failures are delivered through state, never through `completeError`.
  const LibraryNextPageRequested(this.bookmarkId, this.done);

  /// Pager's bookmark UUID; hidden or removed tabs are rejected.
  final String bookmarkId;

  /// Owned by this event until transferred to the concrete read handler.
  final Completer<void> done;

  @override
  List<Object?> get props => [bookmarkId, done];
}

/// Retries current intent, never a captured obsolete query.
final class LibraryRetryRequested extends LibraryEvent {
  /// Also restores a failed dictionary subscription.
  const LibraryRetryRequested();
}

final class _BookmarksReceived extends LibraryEvent {
  const _BookmarksReceived(this.directory);
  final BookmarkDirectory directory;

  @override
  List<Object?> get props => [directory.bookmarks, directory.selected];
}

final class _DataInvalidated extends LibraryEvent {
  const _DataInvalidated();
}

final class _SubscriptionFailed extends LibraryEvent {
  const _SubscriptionFailed(this.error, this.stackTrace, {this.bookmarks = false});
  final Object error;
  final StackTrace stackTrace;
  final bool bookmarks;

  @override
  List<Object?> get props => [error, stackTrace, bookmarks];
}

// A null loading intent cancels obsolete work when selection needs no new SQL.
final class _ReadRequested extends LibraryEvent {
  const _ReadRequested(this.loading, {this.done});
  final LibraryTabLoading? loading;
  final Completer<void>? done;

  @override
  List<Object?> get props => [loading, done];
}
