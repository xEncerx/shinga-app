part of 'package:shinga/features/library/data/repositories/library_repository_impl.dart';

final class _LocalLibraryAssets implements LibraryAssets {
  _LocalLibraryAssets(this._dao, this._entries, this._publications, this._files);

  final LibraryAssetsDao _dao;
  final _DriftLibraryRepository _entries;
  final _PublicationQueue _publications;
  final LibraryImageFiles _files;

  Future<void> recover() => _publications.run(() async {
    await _files.initialize();
    for (final operation in await _dao.operations()) {
      // Ready publication removes the marker in its reference transaction.
      // A surviving marker therefore owns only an abandoned preparation.
      await _files.discard(operation.assetId);
      await _dao.endOperation(operation.assetId);
    }
    for (final ready in await _dao.ready()) {
      if (!_files.exists(ready.id)) throw LibraryAssetFileMissing(ready.id);
    }
    await _collect();
  });

  @override
  Future<String> importCover(String entryId, File input, {PluginCancellationToken? cancellation}) =>
      _publications.run(() async {
        await _entries._requireEntry(entryId);
        final id = newLibraryId();
        var committed = false;
        await _dao.beginOperation(id, DateTime.now().toUtc());
        try {
          final prepared = await _files.prepare(id, input);
          requireLibraryNotCancelled(cancellation);
          await _files.publish(id);
          requireLibraryNotCancelled(cancellation);
          await _publications.transaction(() async {
            await _dao.insertAsset(
              LibraryAssetsTableCompanion.insert(
                id: id,
                byteLength: prepared.byteLength,
                width: prepared.width,
                height: prepared.height,
                format: prepared.format,
                createdAt: DateTime.now().toUtc(),
              ),
            );
            await _entries._writeMetadata(
              entryId,
              LibraryField.cover,
              LibraryOverride.replace(AssetLibraryCover(id)),
            );
            await _dao.endOperation(id);
          }, cancellation);
          committed = true;
          return id;
        } finally {
          if (!committed) {
            await _files.discard(id);
            await _dao.endOperation(id);
          }
        }
      }, cancellation: cancellation);

  @override
  Future<File> resolve(String assetId) => _publications.run(() async {
    if (await _dao.asset(assetId) == null) throw LibraryAssetMissing(assetId);
    return _files.resolve(assetId);
  });

  @override
  Future<void> collect() => _publications.run(_collect);
  Future<void> _collect() async {
    final orphans = await _dao.orphans();
    await _publications.transaction(() async {
      if (orphans.isNotEmpty) await _dao.removeAssets(orphans.map((asset) => asset.id));
      await _entries._collectSnapshots();
    }, null);
    // Remove database metadata before file bytes. An interruption can leave an
    // orphan file for the next collection, never a GC-created dangling reference.
    final protected = <String>{
      for (final asset in await _dao.ready()) asset.id,
      for (final operation in await _dao.operations()) operation.assetId,
    };
    await _files.collectUnprotected(protected);
  }
}
