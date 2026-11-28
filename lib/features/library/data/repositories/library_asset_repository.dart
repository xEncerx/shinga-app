part of 'library_repository_impl.dart';

final class _LocalLibraryAssets implements LibraryAssets {
  _LocalLibraryAssets(this._dao, this._entries, this._publications, this._files);

  final LibraryAssetsDao _dao;
  final LibraryEntriesDao _entries;
  final _PublicationQueue _publications;
  final LibraryImageFiles _files;
  final Map<String, (PreparedCover, PreparedLibraryImage)> _prepared = {};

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
  Future<PreparedCover> prepareCover(String path, {PluginCancellationToken? cancellation}) =>
      _publications.run(() async {
        final id = newLibraryId();
        await _dao.beginOperation(id, DateTime.now().toUtc());
        try {
          final (metadata, bytes) = await _files.prepare(
            id,
            File(path),
            cancellation: cancellation,
          );
          requireLibraryNotCancelled(cancellation);
          final preparation = PreparedCover(id, bytes, metadata.width, metadata.height);
          requireLibraryNotCancelled(cancellation);
          _prepared[id] = (preparation, metadata);
          return preparation;
        } on Object catch (error, stack) {
          try {
            await _files.discard(id);
            await _dao.endOperation(id);
          } on Object catch (cleanup, cleanupStack) {
            Error.throwWithStackTrace(
              LibraryCleanupFailure(error, stack, cleanup, cleanupStack),
              stack,
            );
          }
          Error.throwWithStackTrace(error, stack);
        }
      }, cancellation: cancellation);

  @override
  Future<void> discardCover(PreparedCover preparation) => _publications.run(() async {
    final active = _prepared[preparation.id];
    if (active == null || !identical(active.$1, preparation)) return;
    await _files.discard(preparation.id);
    await _dao.endOperation(preparation.id);
    _prepared.remove(preparation.id);
  });

  Future<void> _publish(PreparedCover preparation) async {
    final active = _prepared[preparation.id];
    if (active == null || !identical(active.$1, preparation)) {
      throw StateError('Cover preparation is not owned by this library');
    }
    if (!_files.exists(preparation.id)) await _files.publish(preparation.id);
  }

  Future<void> _commit(PreparedCover preparation) async {
    final metadata = _prepared[preparation.id]!.$2;
    await _dao.insertAsset(
      LibraryAssetsTableCompanion.insert(
        id: preparation.id,
        byteLength: metadata.byteLength,
        width: metadata.width,
        height: metadata.height,
        format: metadata.format,
        createdAt: DateTime.now().toUtc(),
      ),
    );
    await _dao.endOperation(preparation.id);
  }

  void _committed(PreparedCover preparation) => _prepared.remove(preparation.id);

  Future<void> dispose() async {
    Object? failure;
    StackTrace? stack;
    for (final preparation in _prepared.values.toList()) {
      try {
        await _files.discard(preparation.$1.id);
        await _dao.endOperation(preparation.$1.id);
        _prepared.remove(preparation.$1.id);
      } on Object catch (error, trace) {
        if (failure == null) {
          failure = error;
          stack = trace;
        } else {
          failure = LibraryCleanupFailure(failure, stack!, error, trace);
        }
      }
    }
    try {
      await _collect();
    } on Object catch (error, trace) {
      if (failure == null) {
        failure = error;
        stack = trace;
      } else {
        failure = LibraryCleanupFailure(failure, stack!, error, trace);
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, stack!);
  }

  @override
  Future<ResolvedCover> resolve(String assetId) => _publications.run(() async {
    final asset = await _dao.asset(assetId);
    if (asset == null) throw LibraryAssetMissing(assetId);
    return ResolvedCover(_files.resolve(assetId), asset.width, asset.height);
  });

  @override
  Future<void> collect() => _publications.run(_collect);
  Future<void> _collect() async {
    final orphans = await _dao.orphans();
    await _publications.transaction(() async {
      if (orphans.isNotEmpty) await _dao.removeAssets(orphans.map((asset) => asset.id));
      await _entries.collectSnapshots();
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
