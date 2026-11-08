import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/domain/library_models.dart';

/// Persisted membership dictionary operations without query or UI knowledge.
abstract interface class LibraryBookmarks {
  /// Reads persisted dictionary presentation in user order.
  Future<List<LibraryBookmark>> getAll();

  /// Watches committed dictionary changes.
  Stream<List<LibraryBookmark>> watch();

  /// Creates a UUID custom bookmark with a verbatim name.
  Future<String> create({
    required String name,
    required int argb,
    required BookmarkIcon iconKey,
    required int order,
    PluginCancellationToken? cancellation,
  });

  /// Saves a complete presentation draft atomically; null resets builtin naming.
  Future<void> edit(
    String id, {
    required String? name,
    required int argb,
    required BookmarkIcon iconKey,
    PluginCancellationToken? cancellation,
  });

  /// Persists a complete dictionary permutation in one transaction.
  Future<void> reorder(List<String> ids, {PluginCancellationToken? cancellation});

  /// Atomically reassigns used custom bookmarks before deletion.
  Future<void> remove(String id, {String? reassignTo, PluginCancellationToken? cancellation});
}
