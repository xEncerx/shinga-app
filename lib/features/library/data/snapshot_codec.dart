import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/library/data/library_field_codec.dart';
import 'package:shinga/features/library/data/library_snapshot_json.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// Encodes the complete source result independently of personal overrides.
abstract final class SnapshotCodec {
  /// Captures every details field and the actual runtime environment.
  static String encode(LibrarySnapshot snapshot) {
    final details = snapshot.details;
    final environment = snapshot.environment;
    return jsonEncode(
      LibrarySnapshotJson(
        pluginId: details.preview.reference.source.pluginId,
        titleId: details.preview.reference.titleId,
        installationId: environment.source.installationId,
        digest: environment.digest,
        settingsRevision: environment.settingsRevision,
        locale: environment.locale.value,
        fields: {
          for (final field in LibraryField.values)
            if (field != LibraryField.cover) field.key: _source(field, details),
        },
        coverOriginal: details.preview.cover?.originalUrl?.toString(),
        coverThumbnail: details.preview.cover?.thumbnailUrl?.toString(),
        hasCover: details.preview.cover != null,
        views: details.views,
        favorites: details.favorites,
        rating: details.rating,
        scoredBy: details.scoredBy,
      ).toJson(),
    );
  }

  static Object? _source(LibraryField<Object> field, CatalogTitleDetails details) {
    final value = field.sourceValue(details);
    return value == null ? null : LibraryFieldCodec.encode(field, value);
  }

  /// Restores a source-only snapshot, including all localized collections.
  static LibrarySnapshot decode(String id, String payload, DateTime fetchedAt) {
    final Object? decoded = jsonDecode(payload);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Snapshot must be an object');
    }
    final LibrarySnapshotJson data;
    try {
      data = LibrarySnapshotJson.fromJson(decoded);
      // Generated casts of malformed persisted JSON throw TypeError.
      // ignore: avoid_catching_errors
    } on TypeError catch (error) {
      throw FormatException('Invalid snapshot fields: $error');
    }
    final fields = data.fields;
    T? read<T>(LibraryField<T> field) {
      final value = fields[field.key];
      if (value == null) {
        if (!field.canClear) throw FormatException('Missing snapshot field: ${field.key}');
        return null;
      }
      return LibraryFieldCodec.decode(field, value);
    }

    T requiredField<T>(LibraryField<T> field) =>
        read(field) ?? (throw FormatException('Missing snapshot field: ${field.key}'));

    final source = SourceReference(
      pluginId: data.pluginId,
      installationId: data.installationId,
    );
    Uri? uri(String? value) => value == null ? null : Uri.parse(value);
    return LibrarySnapshot(
      id: id,
      fetchedAt: fetchedAt.toUtc(),
      environment: SourceEnvironment(
        source: source,
        digest: data.digest,
        settingsRevision: data.settingsRevision,
        locale: LocaleTag.tryParse(data.locale) ?? (throw const FormatException('Invalid locale')),
      ),
      details: CatalogTitleDetails(
        preview: CatalogTitlePreview(
          reference: SourceTitleReference(source, data.titleId),
          title: requiredField(LibraryField.title),
          status: read(LibraryField.publicationStatus),
          cover: data.hasCover
              ? CatalogCover(
                  originalUrl: uri(data.coverOriginal),
                  thumbnailUrl: uri(data.coverThumbnail),
                )
              : null,
        ),
        altNames: requiredField(LibraryField.alternativeTitles),
        description: read(LibraryField.description),
        authors: requiredField(LibraryField.authors),
        genres: requiredField(LibraryField.genres),
        categories: requiredField(LibraryField.categories),
        type: read(LibraryField.type),
        chapters: read(LibraryField.chapterCount),
        volumes: read(LibraryField.volumeCount),
        releasedAt: read(LibraryField.publicationStart),
        endedAt: read(LibraryField.publicationEnd),
        views: data.views,
        favorites: data.favorites,
        rating: data.rating,
        scoredBy: data.scoredBy,
      ),
    );
  }
}
