import 'dart:convert';

import 'package:plugin_protocol/plugin_protocol.dart';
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
          'title': _textJson(details.preview.title),
          'alternativeTitles': details.altNames,
          'description': details.description == null ? null : _textJson(details.description!),
          'authors': details.authors,
          'genres': details.genres.map(_textJson).toList(),
          'categories': details.categories.map(_textJson).toList(),
          'type': details.type == null ? null : _textJson(details.type!),
          'publicationStatus': details.preview.status == null
              ? null
              : _textJson(details.preview.status!),
          'publicationStart': details.releasedAt?.toUtc().toIso8601String(),
          'publicationEnd': details.endedAt?.toUtc().toIso8601String(),
          'chapterCount': details.chapters,
          'volumeCount': details.volumes,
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

  static Map<String, Object?> _textJson(LocalizedText value) => {
    for (final entry in value.values.entries) entry.key.value: entry.value,
  };

  static LocalizedText _text(Object? value) {
    final values = {
      for (final entry in (value! as Map).entries)
        LocaleTag.tryParse(entry.key as String) ?? (throw const FormatException('Invalid locale')):
            entry.value as String,
    };
    if (!LocalizedText.hasValues(values.entries) ||
        values.values.any((text) => !LocalizedText.hasNonBlankValue(text))) {
      throw const FormatException('Invalid localized text');
    }
    return LocalizedText(values);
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
    T requiredField<T>(String key, T Function(Object) decode) {
      final value = fields[key];
      if (value == null) throw FormatException('Missing snapshot field: $key');
      try {
        return decode(value);
        // Persisted JSON casts can throw TypeError.
        // ignore: avoid_catching_errors
      } on TypeError catch (error) {
        throw FormatException('Invalid snapshot field $key: $error');
      }
    }

    T? optionalField<T>(String key, T Function(Object) decode) {
      final value = fields[key];
      if (value == null) return null;
      try {
        return decode(value);
        // Persisted JSON casts can throw TypeError.
        // ignore: avoid_catching_errors
      } on TypeError catch (error) {
        throw FormatException('Invalid snapshot field $key: $error');
      }
    }

    List<String> strings(Object value) => List<String>.unmodifiable(value as List);
    List<LocalizedText> texts(Object value) =>
        List<LocalizedText>.unmodifiable((value as List).map(_text));
    DateTime date(Object value) => DateTime.parse(value as String).toUtc();
    int count(Object value) => value as int;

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
          title: requiredField('title', _text),
          status: optionalField('publicationStatus', _text),
          cover: data.hasCover
              ? CatalogCover(
                  originalUrl: uri(data.coverOriginal),
                  thumbnailUrl: uri(data.coverThumbnail),
                )
              : null,
        ),
        altNames: requiredField('alternativeTitles', strings),
        description: optionalField('description', _text),
        authors: requiredField('authors', strings),
        genres: requiredField('genres', texts),
        categories: requiredField('categories', texts),
        type: optionalField('type', _text),
        chapters: optionalField('chapterCount', count),
        volumes: optionalField('volumeCount', count),
        releasedAt: optionalField('publicationStart', date),
        endedAt: optionalField('publicationEnd', date),
        views: data.views,
        favorites: data.favorites,
        rating: data.rating,
        scoredBy: data.scoredBy,
      ),
    );
  }
}
