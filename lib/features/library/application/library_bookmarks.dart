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

  /// Renames a custom/builtin bookmark; null resets a builtin localized name.
  Future<void> rename(String id, String? name, {PluginCancellationToken? cancellation});

  /// Changes persisted unsigned ARGB for either kind of bookmark.
  Future<void> color(String id, int argb, {PluginCancellationToken? cancellation});

  /// Changes the supported application icon identity.
  Future<void> icon(String id, BookmarkIcon value, {PluginCancellationToken? cancellation});

  /// Changes user-controlled dictionary ordering.
  Future<void> reorder(String id, int order, {PluginCancellationToken? cancellation});

  /// Atomically reassigns used custom bookmarks before deletion.
  Future<void> remove(String id, {String? reassignTo, PluginCancellationToken? cancellation});
}
