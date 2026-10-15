import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

/// Russian ReManga catalog using installation-scoped host capabilities.
final class SourceProvider extends SourceProviderBase {
  final _filters = _SearchFilters();

  /// Declares source-owned filters without fetching the site's broader taxonomy.
  @override
  Future<SourceSearchSchema> getSearchSchema() async => _filters.schema;

  /// Keeps the translated filters with the next page, without following remote URLs.
  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final cursor = request.continuation as Map<Object?, Object?>?;
    final page = cursor?['page'] as int? ?? 1;
    final List<SourceHttpField> query;
    if (cursor == null) {
      try {
        SearchSchemaValidator.validateRequest(_filters.schema, request);
      } on SearchSelectionException catch (error) {
        context.logger.warn('ReManga search selection rejected', {
          'reason': error.reason.name,
          'fieldId': error.fieldId,
          'sortId': error.sortId,
        });
        throw const SourceInvalidRequestException();
      }
      query = _filters.query(request);
    } else {
      query = [
        for (final field in (cursor['query']! as List).cast<List<Object?>>())
          SourceHttpField(field[0]! as String, field[1]! as String),
      ];
    }
    return await _getJson(
      '/api/v2/search/catalog/',
      (value) {
        final data = _object(value);
        return SourceSearchResult(
          items: _previews(_list(data['results'], 'results')),
          nextContinuation: data['next'] == null
              ? null
              : {
                  'page': page + 1,
                  'query': [
                    for (final field in query) [field.name, field.value],
                  ],
                },
        );
      },
      query: [...query, SourceHttpField('page', '$page'), const SourceHttpField('count', '30')],
    );
  }

  /// Loads source labels without mapping them to application-owned vocabularies.
  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) => _getJson(
    '/api/v2/titles/${Uri.encodeComponent(id.value)}/',
    (value) => _details(_object(value)),
    endpoint: '/api/v2/titles/{id}/',
  );

  /// Fetches independent home sections concurrently, retaining their display order.
  @override
  Future<SourceHome> getHome() async => SourceHome(
    await Future.wait([
      _getJson(
        '/api/v3/titles/',
        (value) => _home(
          'hot-new',
          'Горячие новинки',
          SourceHomeSectionKind.latest,
          _list(_object(value)['results'], 'results'),
        ),
        query: [const SourceHttpField('slider_type', 'hot_new')],
      ),
      _getJson(
        '/api/v2/titles/sliders/22/',
        (value) => _home('popular-today', 'Популярно сегодня', SourceHomeSectionKind.popular, [
          for (final row in _list(_object(value)['titles'], 'titles'))
            _object(row, 'titles[]')['title'],
        ]),
      ),
      _getJson(
        '/api/v2/titles/last-chapters/',
        (value) => _home('updates', 'Последние обновления', SourceHomeSectionKind.latest, [
          for (final row in _list(_object(value)['results'], 'results'))
            _object(row, 'results[]')['title'],
        ]),
      ),
    ]),
  );

  /// Opens the source's reader rather than constructing chapter URLs in the host.
  @override
  Future<Uri> getInitialReadUrl(SourceTitleId id) async =>
      Uri.parse('https://remanga.org/manga/${Uri.encodeComponent(id.value)}/main');

  // One failure boundary per endpoint, including response mapping. Never log
  // headers, query parameters, response bodies or the requested title ID.
  Future<T> _getJson<T>(
    String path,
    T Function(Object?) parse, {
    List<SourceHttpField> query = const [],
    String? endpoint,
  }) async {
    final token = await context.settings.get<String>('token');
    final label = endpoint ?? path;
    try {
      final response = await context.http.request(
        method: 'GET',
        url: Uri.parse('https://api.remanga.org$path'),
        responseKind: SourceHttpResponseKind.json,
        query: query,
        headers: token == null || token.isEmpty ? {} : {'Authorization': 'Bearer $token'},
      );
      if (response.status < 200 || response.status >= 300) {
        context.logger.error('ReManga HTTP request failed', {
          'endpoint': label,
          'status': response.status,
        });
        throw switch (response.status) {
          400 => const SourceInvalidRequestException(),
          404 => const SourceNotFoundException(),
          429 => const SourceRateLimitedException(),
          _ => const SourceTemporarilyUnavailableException(),
        };
      }
      return parse((response.body as SourceHttpJsonResponse).value);
    } on SourceHttpException catch (error) {
      context.logger.error('ReManga HTTP request failed', {
        'endpoint': label,
        'code': error.code,
      });
      rethrow;
    } catch (error) {
      // D4rt matches native FormatException via `is`, but not a typed catch.
      if (error is FormatException) {
        context.logger.error('ReManga response has an unexpected shape', {
          'endpoint': label,
          'reason': error.message,
        });
        throw const SourceTemporarilyUnavailableException();
      }
      rethrow;
    }
  }
}

LocalizedText _ru(String value) => LocalizedText({LocaleTag.tryParse('ru')!: value});

Map<Object?, Object?> _object(Object? value, [String field = 'response']) {
  if (value is! Map<Object?, Object?>) throw FormatException('$field must be an object');
  return value;
}

List<Object?> _list(Object? value, String field) {
  if (value is! List<Object?>) throw FormatException('$field must be an array');
  return value;
}

String _requiredString(Object? value, String field) {
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$field must be a nonblank string');
  }
  return value;
}

MultiChoiceField _choice(
  String id,
  String label,
  Map<String, String> options, {
  bool exclude = false,
}) => MultiChoiceField(
  id: id,
  label: _ru(label),
  defaultPositiveMode: PositiveMatchMode.any,
  allowExclusion: exclude,
  options: _options(options),
);

// Reuse the same typed declarations for the form and site-parameter translation.
final class _SearchFilters {
  _SearchFilters()
    : lastUpdated = RangeField(
        id: 'last_chapter_uploaded',
        label: _ru('Последняя глава (дней назад)'),
        min: 1,
        max: DateTime.now().toUtc().difference(DateTime.utc(1)).inDays,
        integerOnly: true,
      ),
      issueYear = RangeField(
        id: 'issue_year',
        label: _ru('Год выпуска'),
        min: 1,
        max: DateTime.now().toUtc().year,
        integerOnly: true,
      );

  final MultiChoiceField types = _choice('types', 'Тип', {
    '1': 'Манга',
    '2': 'Манхва',
    '3': 'Маньхуа',
    '4': 'Западный комикс',
    '5': 'Рукомикс',
    '6': 'Индонезийский комикс',
    '7': 'Другое',
    '22': 'Оригиналы',
  }, exclude: true);
  final genres = MultiChoiceField(
    id: 'genres',
    label: _ru('Жанры'),
    options: _options(_SourceOptions.genres),
    defaultPositiveMode: PositiveMatchMode.all,
    positiveModes: [PositiveMatchMode.all, PositiveMatchMode.any],
    allowExclusion: true,
  );
  final categories = MultiChoiceField(
    id: 'categories',
    label: _ru('Категории'),
    options: _options(_SourceOptions.categories),
    defaultPositiveMode: PositiveMatchMode.all,
    positiveModes: [PositiveMatchMode.all, PositiveMatchMode.any],
    allowExclusion: true,
  );
  final MultiChoiceField status = _choice('status', 'Статус', {
    '5': 'Анонс',
    '1': 'Закончен',
    '3': 'Заморожен',
    '6': 'Лицензировано',
    '2': 'Продолжается',
  });
  final chapterCount = RangeField(
    id: 'count_chapters',
    label: _ru('Количество глав'),
    min: 1,
    max: 9999,
    integerOnly: true,
  );
  final MultiChoiceField ageLimit = _choice('age_limit', 'Возрастное ограничение', {
    '0': 'Для всех',
    '1': '16+',
    '2': '18+',
  });
  final rating = RangeField(id: 'rating', label: _ru('Рейтинг'), min: 1, max: 10);
  final RangeField lastUpdated;
  final RangeField issueYear;

  late final List<MultiChoiceField> _choices = [types, genres, categories, status, ageLimit];
  late final List<RangeField> _ranges = [chapterCount, rating, issueYear];

  late final schema = SourceSearchSchema(
    sections: [
      SearchSection(
        id: 'basic',
        label: _ru('Основное'),
        kind: SearchSectionKind.basic,
        fields: [types, genres, categories, status],
      ),
      SearchSection(
        id: 'advanced',
        label: _ru('Дополнительно'),
        kind: SearchSectionKind.advanced,
        fields: [chapterCount, ageLimit, rating, lastUpdated, issueYear],
      ),
    ],
    sorts: [
      for (final entry in {
        'id': 'По новизне',
        'count_chapters': 'По количеству глав',
        'chapter_date': 'По дате обновления',
        'score': 'По популярности',
        'rating': 'По оценке',
        'count_rating': 'По количеству оценок',
        'votes': 'По лайкам',
        'views': 'По просмотрам',
      }.entries)
        SortDefinition(
          id: entry.key,
          label: _ru(entry.value),
          directions: [SourceSortDirection.ascending, SourceSortDirection.descending],
        ),
    ],
  );

  List<SourceHttpField> query(SourceSearchRequest request) {
    final today = DateTime.now().toUtc();
    final query = <SourceHttpField>[
      if (request.query != null) SourceHttpField('search', request.query!),
    ];
    for (final field in _choices) {
      final value = field.read(request);
      if (value == null) continue;
      for (final option in value.included) {
        query.add(SourceHttpField(field.id, option));
      }
      for (final option in value.excluded) {
        query.add(SourceHttpField('exclude_${field.id}', option));
      }
      if ((field == genres || field == categories) &&
          value.positiveMode == PositiveMatchMode.any &&
          value.included.isNotEmpty) {
        query.add(SourceHttpField('unstrict_search_fields', field.id));
      }
    }
    for (final field in _ranges) {
      final value = field.read(request);
      if (value == null) continue;
      if (value.min != null) {
        query.add(
          SourceHttpField(
            '${field.id}_gte',
            field.integerOnly ? '${value.min!.toInt()}' : '${value.min}',
          ),
        );
      }
      if (value.max != null) {
        query.add(
          SourceHttpField(
            '${field.id}_lte',
            field.integerOnly ? '${value.max!.toInt()}' : '${value.max}',
          ),
        );
      }
    }
    final days = lastUpdated.read(request);
    if (days?.max != null) {
      final lower = today.subtract(Duration(days: days!.max!.toInt()));
      if (lower.year < 1) throw const SourceInvalidRequestException();
      query.add(SourceHttpField('${lastUpdated.id}_gte', _date(lower)));
    }
    if (days?.min != null) {
      final upper = today.subtract(Duration(days: days!.min!.toInt()));
      if (upper.year < 1) throw const SourceInvalidRequestException();
      query.add(SourceHttpField('${lastUpdated.id}_lte', _date(upper)));
    }
    final sort = request.sort;
    if (sort != null) {
      query.add(
        SourceHttpField(
          'ordering',
          '${sort.direction == SourceSortDirection.descending ? '-' : ''}${sort.id}',
        ),
      );
    }
    return query;
  }
}

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

SourceHomeSection _home(String id, String label, SourceHomeSectionKind kind, List<Object?> rows) =>
    SourceHomeSection(
      id: id,
      title: _ru(label),
      kind: kind,
      layout: SourceHomeSectionLayout.carousel,
      items: _previews(rows),
    );

List<SourceTitlePreview> _previews(List<Object?> rows) {
  final seen = <String>{};
  final items = <SourceTitlePreview>[];
  for (final value in rows) {
    final row = _object(value, 'title');
    final dir = _requiredString(row['dir'], 'dir');
    if (seen.add(dir)) items.add(_preview(row));
  }
  return items;
}

SourceTitlePreview _preview(Map<Object?, Object?> row) => SourceTitlePreview(
  id: SourceTitleId(_requiredString(row['dir'], 'dir')),
  title: _ru(_requiredString(row['main_name'], 'main_name')),
  cover: _cover(row['cover']),
  status: _metadataLabel(row['status']),
);

LocalizedText? _metadataLabel(Object? value) {
  if (value is! Map) return null;
  final name = value['name'];
  return name is String && name.trim().isNotEmpty ? _ru(name) : null;
}

List<LocalizedText> _metadataLabels(Object? value) {
  final labels = <LocalizedText>[];
  if (value is List) {
    for (final entry in value) {
      final label = _metadataLabel(entry);
      if (label != null) labels.add(label);
    }
  }
  return labels;
}

Uri? _image(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final url = Uri.tryParse(value);
  if (url == null) return null;
  final resolved = Uri.parse('https://remanga.org/').resolveUri(url);
  return resolved.scheme == 'https' || resolved.scheme == 'http' ? resolved : null;
}

SourceCover? _cover(Object? value) {
  if (value is! Map) return null;
  final original = _image(value['high']) ?? _image(value['mid']) ?? _image(value['low']);
  final thumbnail = _image(value['low']) ?? original;
  return original == null && thumbnail == null
      ? null
      : SourceCover(originalUrl: original, thumbnailUrl: thumbnail);
}

int? _count(Object? value) => value is int && value >= 0 ? value : null;

String? _cleanDescription(String? text) {
  if (text == null) return null;
  final cleaned = text
      .replaceAll(RegExp(r'<br\b[^>]*>|</(?:p|div|li)\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>|\[/?character(?:=[^\]]+)?\]', caseSensitive: false), '')
      .replaceAll(
        RegExp(
          r'&(?:#\d+|#x[0-9a-f]+|[a-z][a-z0-9]*);',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\n\s*\n'), '\n')
      .trim();
  return cleaned.isEmpty ? null : cleaned;
}

SourceTitleDetails _details(Map<Object?, Object?> row) {
  final preview = _preview(row);
  final names = <String>{};
  final secondary = row['secondary_name'];
  if (secondary is String && secondary.trim().isNotEmpty && secondary != row['main_name']) {
    names.add(secondary.trim());
  }
  final others = row['another_name'];
  if (others is String) {
    for (final name in others.split(' / ')) {
      if (name.trim().isNotEmpty && name.trim() != row['main_name']) names.add(name.trim());
    }
  }
  final authors = <String>{};
  if (row['creators'] is List) {
    for (final value in row['creators']! as List) {
      if (value is Map &&
          [1, 4, 5].contains(value['type']) &&
          value['name'] is String &&
          (value['name'] as String).trim().isNotEmpty) {
        authors.add((value['name'] as String).trim());
      }
    }
  }
  final year = row['issue_year'];
  final rawRating = row['avg_rating'];
  final rating = rawRating is num
      ? rawRating.toDouble()
      : rawRating is String
      ? double.tryParse(rawRating)
      : null;
  final rawDescription = row['description'];
  final description = _cleanDescription(rawDescription is String ? rawDescription : null);
  return SourceTitleDetails(
    id: preview.id,
    title: preview.title,
    cover: preview.cover,
    status: preview.status,
    type: _metadataLabel(row['type']),
    altNames: names.isEmpty ? {} : {LocaleTag.tryParse('ru')!: names.toList()},
    chapters: _count(row['count_chapters']),
    views: _count(row['total_views']),
    volumes: _count(row['count_volumes']),
    favorites: _count(row['count_bookmarks']),
    scoredBy: _count(row['count_rating']),
    rating: rating != null && rating.isFinite ? rating : null,
    releasedAt: year is int && year >= 1 && year <= 9999 ? DateTime.utc(year) : null,
    genres: _metadataLabels(row['genres']),
    categories: _metadataLabels(row['categories']),
    authors: authors.toList(),
    description: description == null ? null : _ru(description),
  );
}

// Service option IDs, order, and Russian display labels are source-owned.
final class _SourceOptions {
  static const genres = <String, String>{
    '3': 'Боевые искусства',
    '5': 'Гарем',
    '6': 'Гендерная интрига',
    '7': 'Героическое фэнтези',
    '8': 'Детектив',
    '9': 'Дзёсэй',
    '10': 'Додзинси',
    '11': 'Драма',
    '13': 'История',
    '14': 'Киберпанк',
    '15': 'Кодомо',
    '50': 'Комедия',
    '17': 'Махо-сёдзё',
    '18': 'Меха',
    '19': 'Мистика',
    '51': 'Мурим',
    '20': 'Научная фантастика',
    '21': 'Повседневность',
    '22': 'Постапокалиптика',
    '23': 'Приключения',
    '24': 'Психология',
    '25': 'Романтика',
    '27': 'Сверхъестественное',
    '28': 'Сёдзё',
    '29': 'Сёдзё-ай',
    '30': 'Сёнэн',
    '32': 'Спорт',
    '242': 'Студенты',
    '33': 'Сэйнэн',
    '34': 'Трагедия',
    '35': 'Триллер',
    '36': 'Ужасы',
    '37': 'Фантастика',
    '38': 'Фэнтези',
    '39': 'Школьники',
    '2': 'Экшен',
    '16': 'Элементы юмора',
    '42': 'Эротика',
    '40': 'Этти',
    '41': 'Юри',
  };
  static const categories = <String, String>{
    '47': 'Алхимия',
    '121': 'Амнезия',
    '48': 'Ангелы',
    '127': 'Аниме',
    '26': 'Антигерой',
    '49': 'Антиутопия',
    '50': 'Апокалипсис',
    '117': 'Аристократия',
    '51': 'Армия',
    '52': 'Артефакты',
    '45': 'Боги',
    '122': 'Бои на мечах',
    '54': 'Борьба за власть',
    '55': 'Будущее',
    '6': 'В цвете',
    '5': 'Веб',
    '56': 'Вестерн',
    '35': 'Видеоигры',
    '57': 'Владыка демонов',
    '59': 'Волшебные существа',
    '60': 'Воспоминания из другого мира',
    '41': 'Выживание',
    '63': 'ГГ женщина',
    '110': 'ГГ имба',
    '64': 'ГГ мужчина',
    '123': 'ГГ не человек',
    '61': 'Геймеры',
    '62': 'Гильдии',
    '23': 'Горничные',
    '125': 'Грузовик-сан',
    '28': 'Гяру',
    '15': 'Демоны',
    '67': 'Дружба',
    '8': 'Ёнкома',
    '69': 'Жестокий мир',
    '70': 'Животные компаньоны',
    '19': 'Зверолюди',
    '14': 'Зомби',
    '73': 'Игровые элементы',
    '115': 'Исекай',
    '76': 'Космос',
    '36': 'Криминал',
    '16': 'Кулинария',
    '18': 'Культивация',
    '108': 'Лоли',
    '78': 'Магическая академия',
    '22': 'Магия',
    '17': 'Медицина',
    '79': 'Месть',
    '38': 'Монстры',
    '39': 'Музыка',
    '80': 'Навыки',
    '81': 'Наёмники',
    '82': 'Насилие / жестокость',
    '824': 'Научпоп',
    '83': 'Нежить',
    '30': 'Ниндзя',
    '40': 'Обратный Гарем',
    '31': 'Офисные работники',
    '85': 'Пародия',
    '86': 'Подземелья',
    '87': 'Политика',
    '32': 'Полиция',
    '43': 'Путешествия во времени',
    '88': 'Разумные расы',
    '68': 'Ранги силы',
    '13': 'Реинкарнация',
    '89': 'Роботы',
    '90': 'Рыцари',
    '33': 'Самураи',
    '10': 'Сборник',
    '11': 'Сингл',
    '91': 'Система',
    '93': 'Скрытие личности',
    '94': 'Спасение мира',
    '25': 'Средневековье',
    '92': 'Стимпанк',
    '95': 'Супер герои',
    '34': 'Традиционные игры',
    '109': 'Тупой ГГ',
    '111': 'Умный ГГ',
    '124': 'Упоротость',
    '114': 'Управление территорией',
    '126': 'Учебное заведение',
    '96': 'Учитель / ученик',
    '12': 'Хентай',
    '21': 'Хикикомори',
    '99': 'Шантаж',
  };
}

List<ChoiceOption> _options(Map<String, String> labels) => [
  for (final entry in labels.entries) ChoiceOption(id: entry.key, label: _ru(entry.value)),
];
