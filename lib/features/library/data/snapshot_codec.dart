import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Encodes the complete source result independently of personal overrides.
abstract final class SnapshotCodec {
  /// Captures every details field and the actual runtime environment.
  static String encode(LibrarySnapshot snapshot) {
    final details = snapshot.details;
    final environment = snapshot.environment;
    return jsonEncode({
      'pluginId': details.preview.reference.source.pluginId,
      'titleId': details.preview.reference.titleId,
      'installationId': environment.source.installationId,
      'digest': environment.digest,
      'settingsRevision': environment.settingsRevision,
      'locale': environment.locale.value,
      'fields': {
        for (final field in LibraryField.values)
          if (field != LibraryField.cover) field.key: _source(field, details),
      },
      'coverOriginal': details.preview.cover?.originalUrl?.toString(),
      'coverThumbnail': details.preview.cover?.thumbnailUrl?.toString(),
      'hasCover': details.preview.cover != null,
      'views': details.views,
      'favorites': details.favorites,
      'rating': details.rating,
      'scoredBy': details.scoredBy,
    });
  }

  static Object? _source(LibraryField<Object> field, CatalogTitleDetails details) {
    final value = field.sourceValue(details);
    return value == null ? null : field.encode(value);
  }

  /// Restores a source-only snapshot, including all localized collections.
  static LibrarySnapshot decode(String id, String payload, DateTime fetchedAt) {
    final map = (jsonDecode(payload) as Map).cast<String, Object?>();
    final fields = (map['fields']! as Map).cast<String, Object?>();
    T? read<T>(LibraryField<T> field) {
      final value = fields[field.key];
      return value == null ? null : field.decode(value);
    }

    final source = SourceReference(
      pluginId: map['pluginId']! as String,
      installationId: map['installationId']! as String,
    );
    Uri? uri(String field) => map[field] == null ? null : Uri.parse(map[field]! as String);
    return LibrarySnapshot(
      id: id,
      fetchedAt: fetchedAt.toUtc(),
      environment: SourceEnvironment(
        source: source,
        digest: map['digest']! as String,
        settingsRevision: map['settingsRevision']! as int,
        locale: LocaleTag.tryParse(map['locale']! as String)!,
      ),
      details: CatalogTitleDetails(
        preview: CatalogTitlePreview(
          reference: SourceTitleReference(source, map['titleId']! as String),
          title: read(LibraryField.title)!,
          status: read(LibraryField.publicationStatus),
          cover: map['hasCover'] == true
              ? CatalogCover(originalUrl: uri('coverOriginal'), thumbnailUrl: uri('coverThumbnail'))
              : null,
        ),
        altNames: read(LibraryField.alternativeTitles)!,
        description: read(LibraryField.description),
        authors: read(LibraryField.authors)!,
        genres: read(LibraryField.genres)!,
        categories: read(LibraryField.categories)!,
        type: read(LibraryField.type),
        chapters: read(LibraryField.chapterCount),
        volumes: read(LibraryField.volumeCount),
        releasedAt: read(LibraryField.publicationStart),
        endedAt: read(LibraryField.publicationEnd),
        views: map['views'] as int?,
        favorites: map['favorites'] as int?,
        rating: (map['rating'] as num?)?.toDouble(),
        scoredBy: map['scoredBy'] as int?,
      ),
    );
  }
}
