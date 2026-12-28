import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:plugin_protocol/plugin_values.dart' show LocalizedText;
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Acquires provider data outside publication and owns the offline store.
final class LibraryApplication {
  LibraryApplication._(this.store, this._sources, this.assets);

  /// Opens the validated host root. Sources and image preparation are borrowed.
  static Future<LibraryApplication> open(
    Directory root,
    LibrarySources sources,
    LibraryAssets assets,
  ) async => LibraryApplication._(await LibraryStore.open(root), sources, assets);

  /// Borrowed by screens for local edits and committed observations.
  final LibraryStore store;
  final LibrarySources _sources;

  /// Picker normalization, independent of storage publication.
  final LibraryAssets assets;
  final _work = <Future<void>>{};
  Future<void>? _closing;

  Future<T> _admit<T>(Future<T> Function() body) {
    if (_closing != null) return Future.error(WriteFailure.closed);
    if (_work.length >= 8) return Future.error(WriteFailure.busy);
    final result = Future<T>.sync(body);
    final settled = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _work.add(settled);
    unawaited(settled.whenComplete(() => _work.remove(settled)));
    return result;
  }

  /// Reads a source without creating membership. Missing installations leave
  /// already saved entries unaffected.
  Future<Snapshot> preview(SourceKey key, {PluginCancellationToken? cancellation}) =>
      _admit(() => _fetch(key, cancellation));

  Future<Snapshot> _fetch(SourceKey key, PluginCancellationToken? cancellation) async {
    _check(cancellation);
    final result = await _sources.fetch(key, cancellation: cancellation);
    _check(cancellation);
    return switch (result) {
      SourceSuccess<CatalogTitleDetails>() => _captureSnapshot(key, result),
      SourceFailure<CatalogTitleDetails>(:final reason) => throw LibrarySourceFailure(key, reason),
      SourceUnsupported<CatalogTitleDetails>() => throw LibrarySourceUnsupported(key),
    };
  }

  void _check(PluginCancellationToken? token) {
    if (token?.isCancelled ?? false) throw const LibraryCancelled();
  }

  /// Publishes only at a vacant key. Cancellation ends at store handoff.
  Future<EntryTarget> add(
    SourceKey key, {
    required String bookmarkId,
    PluginCancellationToken? cancellation,
  }) => _admit(() async {
    final bookmark = LibraryId(bookmarkId);
    if (!(await store.bookmarkSelection()).order.contains(bookmark)) {
      throw WriteFailure.bookmarkMissing;
    }
    final source = await _fetch(key, cancellation);
    _check(cancellation);
    return await store.add(key, source, bookmark);
  });

  /// Rechecks the displayed incarnation after acquiring its current installation.
  Future<EntryTarget> refresh(EntryTarget target, {PluginCancellationToken? cancellation}) =>
      _admit(() async {
        final source = await _fetch(target.key, cancellation);
        _check(cancellation);
        return await store.refresh(target, source);
      });

  /// Publishes a new binding only if the confirmed origin is still current.
  Future<EntryTarget> transfer(
    EntryTarget origin,
    SourceKey destination, {
    PluginCancellationToken? cancellation,
  }) => _admit(() async {
    final source = await _fetch(destination, cancellation);
    _check(cancellation);
    return await store.transfer(origin, destination, source);
  });

  /// Resolves the installed provider for a logical source, not historical execution.
  Future<SourceResult<Uri>> readUrl(SourceKey key, PluginCancellationToken cancellation) =>
      _admit(() => _sources.readUrl(key, cancellation));

  /// Drains admitted acquisition before releasing storage and plugin borrowers.
  Future<void> dispose() => _closing ??= _dispose();
  Future<void> _dispose() async {
    await Future.wait(_work.toList());
    await store.dispose();
  }
}

/// Checks execution identity and captures only portable source attribution.
Snapshot _captureSnapshot(SourceKey key, SourceSuccess<CatalogTitleDetails> result) {
  final environment = result.environment;
  final value = result.value;
  final preview = value.preview;
  if (preview.reference.titleId != key.titleId ||
      preview.reference.source != environment.source ||
      environment.source.pluginId != key.pluginId) {
    throw LibrarySourceIdentityMismatch(key, preview.reference, environment.source);
  }
  Map<String, String> labels(LocalizedText text) => {
    for (final item in text.values.entries) item.key.value: item.value,
  };
  final cover = preview.cover;
  return Snapshot(
    key: key,
    fetchedAt: DateTime.now(),
    locale: environment.locale.value,
    // Registry signatures use unpadded base64url, portable digests use hex.
    pluginDigest: base64Url
        .decode(base64Url.normalize(environment.digest))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(),
    title: labels(preview.title),
    alternativeTitles: value.altNames,
    authors: value.authors,
    genres: value.genres.map(labels).toList(),
    categories: value.categories.map(labels).toList(),
    description: value.description == null ? null : labels(value.description!),
    type: value.type == null ? null : labels(value.type!),
    publicationStatus: preview.status == null ? null : labels(preview.status!),
    publicationStart: value.releasedAt,
    publicationEnd: value.endedAt,
    chapterCount: value.chapters,
    volumeCount: value.volumes,
    views: value.views,
    favorites: value.favorites,
    rating: value.rating,
    scoredBy: value.scoredBy,
    cover: cover == null
        ? null
        : SourceCover(
            original: cover.originalUrl?.toString(),
            thumbnail: cover.thumbnailUrl?.toString(),
          ),
  );
}
