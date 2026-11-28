import 'package:shinga/features/library/data/library_cover_override_json.dart';
import 'package:shinga/features/library/domain/library_models.dart';

/// Converts editable values at the persistence boundary.
abstract final class LibraryFieldCodec {
  /// Encodes a replacement according to its field identity.
  static Object encode<T>(LibraryField<T> field, T value) {
    if (field == LibraryField.title ||
        field == LibraryField.description ||
        field == LibraryField.type ||
        field == LibraryField.publicationStatus ||
        field == LibraryField.genres ||
        field == LibraryField.categories) {
      return value as Object;
    }
    if (field == LibraryField.cover) {
      return switch (value as LibraryCover) {
        UrlLibraryCover(:final url) => LibraryCoverOverrideJson(
          kind: 'url',
          url: url.toString(),
        ).toJson(),
        AssetLibraryCover(:final assetId) => LibraryCoverOverrideJson(
          kind: 'asset',
          assetId: assetId,
        ).toJson(),
        SourceLibraryCover() => throw const FormatException('Source cover cannot be overridden'),
      };
    }
    if (field == LibraryField.publicationStart || field == LibraryField.publicationEnd) {
      return (value as DateTime).toUtc().toIso8601String();
    }
    if (field == LibraryField.alternativeTitles ||
        field == LibraryField.authors ||
        field == LibraryField.chapterCount ||
        field == LibraryField.volumeCount) {
      return value as Object;
    }
    throw ArgumentError.value(field, 'field');
  }

  /// Decodes an immutable replacement and rejects unsupported values.
  static T decode<T>(LibraryField<T> field, Object? value) {
    final Object result;
    try {
      result = _decodeValue(field, value);
      // Persisted JSON casts can throw TypeError; translate only at this boundary.
      // ignore: avoid_catching_errors
    } on TypeError catch (error) {
      throw FormatException('Invalid ${field.key} value: $error');
    }
    return result as T;
  }

  static Object _decodeValue<T>(LibraryField<T> field, Object? value) {
    final Object result;
    if (field == LibraryField.title ||
        field == LibraryField.description ||
        field == LibraryField.type ||
        field == LibraryField.publicationStatus) {
      result = value! as String;
    } else if (field == LibraryField.cover) {
      final cover = LibraryCoverOverrideJson.fromJson((value! as Map).cast<String, Object?>());
      result = switch (cover.kind) {
        'url' => _urlCover(cover.url),
        'asset' => AssetLibraryCover(
          cover.assetId ?? (throw const FormatException('Missing asset ID')),
        ),
        _ => throw const FormatException('Unknown cover alternative'),
      };
    } else if (field == LibraryField.publicationStart || field == LibraryField.publicationEnd) {
      result = DateTime.parse(value! as String).toUtc();
    } else if (field == LibraryField.alternativeTitles ||
        field == LibraryField.authors ||
        field == LibraryField.genres ||
        field == LibraryField.categories) {
      result = List<String>.unmodifiable(value! as List);
    } else if (field == LibraryField.chapterCount || field == LibraryField.volumeCount) {
      result = value! as int;
    } else {
      throw ArgumentError.value(field, 'field');
    }
    return result;
  }

  static UrlLibraryCover _urlCover(String? value) {
    final url = Uri.parse(value ?? (throw const FormatException('Missing cover URL')));
    if (!url.hasAuthority || !const ['http', 'https'].contains(url.scheme)) {
      throw const FormatException('Invalid cover URL');
    }
    return UrlLibraryCover(url);
  }
}
