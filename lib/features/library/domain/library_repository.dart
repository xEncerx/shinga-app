import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/domain/library_models.dart';

/// Current logical binding and its race-protection generation.
final class LibraryBinding {
  /// Captures only source identity needed by an in-flight source operation.
  const LibraryBinding(this.key, this.revision);

  /// Current logical provider/title key.
  final LibraryKey key;

  /// Changes whenever the source binding/snapshot is replaced.
  final int revision;
}

/// Rejects cancellation only before native commit ownership has been handed off.
void requireLibraryNotCancelled(PluginCancellationToken? cancellation) {
  if (cancellation?.isCancelled ?? false) throw const LibraryCancelled();
}

/// Atomic local operations expressed without database rows or query details.
///
/// Expected local errors are [LibraryFailure]; programming errors remain unchanged.
abstract interface class LibraryRepository {
  /// Reads a complete local membership projection.
  Future<LibraryEntry?> get(String id);

  /// Reads stable local creation order.
  Future<List<LibraryEntry>> getAll();

  /// Watches coherent committed projections and their dependent metadata/state.
  Stream<List<LibraryEntry>> watch();

  /// Watches one committed membership and emits null after removal.
  Stream<LibraryEntry?> watchEntry(String id);

  /// Watches a database-filtered prefix, including unseen membership changes.
  Stream<LibraryPage> watchQuery(LibraryQuery query, {required int limit});

  /// Reads a single SQL-filtered prefix with a limit-plus-one sentinel.
  Future<LibraryPage> readQuery(LibraryQuery query, {required int limit});

  /// Signals conservative dependent-table invalidation without reading title data.
  ///
  /// Native hints may follow rollback and do not prove a successful commit.
  /// Consumers reread committed state; dictionary-only edits do not signal.
  Stream<void> watchInvalidation();

  /// Reads bounded logical-key overlays without source execution.
  Future<Map<LibraryKey, LibraryRef>> refs(Iterable<LibraryKey> keys);

  /// Watches logical key to bookmark ID overlays without decoding title payloads.
  Stream<Map<LibraryKey, String>> watchBookmarkRefs(List<LibraryKey> keys);

  /// Validates a selected bookmark before obtaining source metadata.
  Future<void> requireBookmark(String bookmarkId);

  /// Reads the race-protection binding before a source operation.
  Future<LibraryBinding> binding(String id);

  /// Atomically creates a membership from already-obtained full source details.
  Future<String> add(
    LibraryKey key,
    LibrarySnapshot snapshot,
    String bookmarkId, {
    PluginCancellationToken? cancellation,
  });

  /// Replaces source metadata only if the membership still has its captured binding.
  Future<void> replaceSource(
    String id,
    int expectedBinding,
    LibraryKey destination,
    LibrarySnapshot snapshot, {
    PluginCancellationToken? cancellation,
  });

  /// Removes membership and dependent values, retaining only a portable tombstone.
  Future<void> remove(String id, {PluginCancellationToken? cancellation});
}
