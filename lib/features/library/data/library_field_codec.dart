import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/library/data/library_cover_override_json.dart';
import 'package:shinga/features/library/domain/library_models.dart';

/// Converts editable values at the persistence boundary.
abstract final class LibraryFieldCodec {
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

  /// Encodes a replacement according to its field identity.
  static Object encode<T>(LibraryField<T> field, T value) {
    if (field == LibraryField.title ||
        field == LibraryField.description ||
        field == LibraryField.type ||
        field == LibraryField.publicationStatus) {
      return _textJson(value as LocalizedText);
    }
    if (field == LibraryField.genres || field == LibraryField.categories) {
      return (value as List<LocalizedText>).map(_textJson).toList();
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
      result = _text(value);
    } else if (field == LibraryField.genres || field == LibraryField.categories) {
      result = List<LocalizedText>.unmodifiable((value! as List).map(_text));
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
    } else if (field == LibraryField.alternativeTitles || field == LibraryField.authors) {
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
