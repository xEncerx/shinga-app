import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Resolves logical bindings through the live manager on every source call.
final class CatalogLibrarySources implements LibrarySources {
  /// Uses the source-only APIs without modifying their execution semantics.
  const CatalogLibrarySources(this.manager, this.catalog);

  /// Current installation registry facade, not plugin storage.
  final PluginManagerApi manager;

  /// Production source execution facade.
  final SourceCatalogApi catalog;

  @override
  Future<SourceResult<CatalogTitleDetails>> fetch(
    LibraryKey key, {
    PluginCancellationToken? cancellation,
  }) {
    final installed = manager.installed.where((entry) => entry.reference.pluginId == key.pluginId);
    if (installed.isEmpty) return Future.value(const SourceFailure(SourceMissing()));
    return catalog.getTitle(
      SourceTitleReference(installed.single.reference, key.titleId),
      cancellation: cancellation,
    );
  }
}
