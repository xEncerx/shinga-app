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

  SourceTitleReference? _current(SourceKey key) {
    final installed = manager.installed.where((entry) => entry.reference.pluginId == key.pluginId);
    if (installed.isEmpty) return null;
    return SourceTitleReference(installed.single.reference, key.titleId);
  }

  @override
  Future<SourceResult<Uri>> readUrl(SourceKey key, PluginCancellationToken cancellation) {
    final reference = _current(key);
    if (reference == null) return Future.value(const SourceFailure(SourceMissing()));
    return catalog.getInitialReadUrl(reference, cancellation: cancellation);
  }

  @override
  Future<SourceResult<CatalogTitleDetails>> fetch(
    SourceKey key, {
    PluginCancellationToken? cancellation,
  }) {
    final reference = _current(key);
    if (reference == null) return Future.value(const SourceFailure(SourceMissing()));
    return catalog.getTitle(
      reference,
      cancellation: cancellation,
    );
  }
}
