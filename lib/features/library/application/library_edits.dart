import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/library_models.dart';

/// Consumer mutations always publish one coherent aggregate revision.
abstract interface class LibraryEdits {
  /// Publishes only the supplied metadata intents and optional prepared cover
  /// in one aggregate revision. A failed save leaves preparation ownership
  /// with the caller for retry or discard.
  Future<void> metadataPatch(
    String id,
    Map<LibraryField<Object>, LibraryOverride<Object>> patch, {
    PreparedCover? cover,
    PluginCancellationToken? cancellation,
  });

  /// Changes the independent favorite marker.
  Future<void> favorite(String id, bool value, {PluginCancellationToken? cancellation});

  /// Stores a nullable score from 1 through 10 and returns its committed revision.
  Future<int> rating(String id, int? value, {PluginCancellationToken? cancellation});

  /// Replaces the one plain-text note verbatim.
  Future<void> note(String id, String value, {PluginCancellationToken? cancellation});

  /// Replaces only the manual chapter string.
  Future<void> chapter(String id, String value, {PluginCancellationToken? cancellation});

  /// Replaces only the manual volume string.
  Future<void> volume(String id, String value, {PluginCancellationToken? cancellation});

  /// Replaces both verbatim manual checkpoints in one committed revision.
  Future<void> checkpoint(
    String id, {
    required String chapter,
    required String volume,
    PluginCancellationToken? cancellation,
  });

  /// Replaces the saved URL verbatim without source correspondence checks.
  Future<void> readUrl(String id, String? value, {PluginCancellationToken? cancellation});

  /// Changes the required existing bookmark.
  Future<void> bookmark(String id, String bookmarkId, {PluginCancellationToken? cancellation});
}
