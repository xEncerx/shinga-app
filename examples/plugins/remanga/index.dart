import 'dart:convert';

import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';

/// Russian ReManga catalog using installation-scoped host capabilities.
final class SourceProvider extends SourceProviderBase {
  final DateTime _today = _calendarDay(DateTime.now().toUtc());

  @override
  Future<SourceSearchSchema> getSearchSchema() async => _schema(_today);

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    final schema = await getSearchSchema();
    try {
      SearchSchemaValidator.validateRequest(schema, request);
    } on SearchSelectionException {
      throw const SourceInvalidRequestException();
    }
    final flow = _SearchFlow.fromRequest(request, _today);
    final data = _object(await _get('/api/v2/search/catalog/', flow.fields()));
    final items = _previews(_list(data['results']));
    return SourceSearchResult(
      items: items,
      nextContinuation: data['next'] == null ? null : flow.next(),
    );
  }

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async =>
      _details(_object(await _get('/api/v2/titles/${Uri.encodeComponent(id.value)}/', const [])));

  @override
  Future<SourceHome> getHome() async {
    final latest = _object(
      await _get('/api/v3/titles/', [const SourceHttpField('slider_type', 'hot_new')]),
    );
    final popular = _object(await _get('/api/v2/titles/sliders/22/', const []));
    final updates = _object(await _get('/api/v2/titles/last-chapters/', const []));
    return SourceHome([
      _home('hot-new', 'Горячие новинки', SourceHomeSectionKind.latest, _list(latest['results'])),
      _home('popular-today', 'Популярно сегодня', SourceHomeSectionKind.popular, [
        for (final row in _list(popular['titles'])) _object(row)['title'],
      ]),
      _home('updates', 'Последние обновления', SourceHomeSectionKind.latest, [
        for (final row in _list(updates['results'])) _object(row)['title'],
      ]),
    ]);
  }

  @override
  Future<Uri> getInitialReadUrl(SourceTitleId id) async =>
      Uri.parse('https://remanga.org/manga/${Uri.encodeComponent(id.value)}/main');

  Future<Object?> _get(String path, List<SourceHttpField> query) async {
    final token = await context.settings.get<String>('token');
    final response = await context.http.request(
      method: 'GET',
      url: Uri.parse('https://api.remanga.org$path'),
      responseKind: SourceHttpResponseKind.json,
      query: query,
      headers: token == null || token.isEmpty ? {} : {'Authorization': 'Bearer $token'},
    );
    if (response.status == 404) throw const SourceNotFoundException();
    if (response.status == 429) throw const SourceRateLimitedException();
    if (response.status == 400) throw const SourceInvalidRequestException();
    if (response.status < 200 || response.status >= 300) {
      throw const SourceTemporarilyUnavailableException();
    }
    return (response.body as SourceHttpJsonResponse).value;
  }
}

DateTime _calendarDay(DateTime instant) => DateTime.utc(instant.year, instant.month, instant.day);

LocalizedText _ru(String value) => LocalizedText({LocaleTag.tryParse('ru')!: value});

Map<Object?, Object?> _object(Object? value) {
  if (value is! Map<Object?, Object?>) throw const SourceTemporarilyUnavailableException();
  return value;
}

List<Object?> _list(Object? value) {
  if (value is! List<Object?>) throw const SourceTemporarilyUnavailableException();
  return value;
}

MultiChoiceField _choice(
  String id,
  String label,
  Map<String, String> options, {
  bool exclude = false,
  Map<String, TitleType> types = const {},
  Map<String, TitleStatus> statuses = const {},
}) => MultiChoiceField(
  id: id,
  label: _ru(label),
  defaultPositiveMode: PositiveMatchMode.any,
  allowExclusion: exclude,
  options: [
    for (final entry in options.entries)
      if (types.containsKey(entry.key))
        ChoiceOption.type(id: entry.key, value: types[entry.key]!)
      else if (statuses.containsKey(entry.key))
        ChoiceOption.status(id: entry.key, value: statuses[entry.key]!)
      else
        ChoiceOption.local(id: entry.key, label: _ru(entry.value)),
  ],
);
SourceSearchSchema _schema(DateTime today) => SourceSearchSchema(
  sections: [
    SearchSection(
      id: 'basic',
      label: _ru('Основное'),
      kind: SearchSectionKind.basic,
      fields: [
        _choice(
          'types',
          'Тип',
          {
            '1': 'Манга',
            '2': 'Манхва',
            '3': 'Маньхуа',
            '4': 'Западный комикс',
            '5': 'Рукомикс',
            '6': 'Индонезийский комикс',
            '7': 'Другое',
            '22': 'Оригиналы',
          },
          exclude: true,
          types: _TitleMappings.types,
        ),
        MultiChoiceField(
          id: 'genres',
          label: _ru('Жанры'),
          options: _genreOptions(),
          defaultPositiveMode: PositiveMatchMode.all,
          positiveModes: [PositiveMatchMode.all, PositiveMatchMode.any],
          allowExclusion: true,
        ),
        MultiChoiceField(
          id: 'categories',
          label: _ru('Категории'),
          options: _categoryOptions(),
          defaultPositiveMode: PositiveMatchMode.all,
          positiveModes: [PositiveMatchMode.all, PositiveMatchMode.any],
          allowExclusion: true,
        ),
        _choice('status', 'Статус', {
          '5': 'Анонс',
          '1': 'Закончен',
          '3': 'Заморожен',
          '6': 'Лицензировано',
          '2': 'Продолжается',
        }, statuses: _TitleMappings.statuses),
      ],
    ),
    SearchSection(
      id: 'advanced',
      label: _ru('Дополнительно'),
      kind: SearchSectionKind.advanced,
      fields: [
        RangeField(
          id: 'count_chapters',
          label: _ru('Количество глав'),
          min: 1,
          max: 9999,
          integerOnly: true,
        ),
        _choice('age_limit', 'Возрастное ограничение', {'0': 'Для всех', '1': '16+', '2': '18+'}),
        RangeField(id: 'rating', label: _ru('Рейтинг'), min: 1, max: 10),
        RangeField(
          id: 'last_chapter_uploaded',
          label: _ru('Последняя глава (дней назад)'),
          min: 1,
          max: today.difference(DateTime.utc(1)).inDays,
          integerOnly: true,
        ),
        RangeField(
          id: 'issue_year',
          label: _ru('Год выпуска'),
          min: 1,
          max: today.year,
          integerOnly: true,
        ),
      ],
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

// Persist translated dates, not a remote URL; bind the opaque cursor to all inputs.
final class _SearchFlow {
  _SearchFlow(this.binding, this.query, this.day, this.page);

  factory _SearchFlow.fromRequest(SourceSearchRequest request, DateTime today) {
    final selected = <String, Object?>{};
    for (final entry in request.values.entries) {
      final value = entry.value;
      if (value is MultiChoiceValue) {
        selected[entry.key] = [value.positiveMode.id, value.included, value.excluded];
      }
      if (value is RangeValue) {
        selected[entry.key] = [value.min, value.max];
      }
    }
    final keys = selected.keys.toList()..sort();
    final binding = jsonEncode([
      request.query,
      {for (final key in keys) key: selected[key]},
      request.sort?.id,
      request.sort?.direction.id,
    ]);
    final cursor = request.continuation;
    if (cursor != null) {
      if (cursor is! Map ||
          cursor.length != 4 ||
          cursor['v'] != 1 ||
          cursor['binding'] != binding ||
          cursor['page'] is! int ||
          (cursor['page'] as int) < 2 ||
          cursor['day'] is! String) {
        throw const SourceInvalidRequestException();
      }
      final day = DateTime.tryParse('${cursor['day']}T00:00:00.000Z');
      if (day == null || _date(day) != cursor['day'] || day.isAfter(today) || day.year < 1) {
        throw const SourceInvalidRequestException();
      }
      return _SearchFlow(
        binding,
        _translate(request, day),
        cursor['day'] as String,
        cursor['page'] as int,
      );
    }
    return _SearchFlow(binding, _translate(request, today), _date(today), 1);
  }

  final String binding;
  final List<List<String>> query;
  final int page;
  final String day;

  List<SourceHttpField> fields() => [
    for (final pair in query) SourceHttpField(pair[0], pair[1]),
    SourceHttpField('page', '$page'),
    const SourceHttpField('count', '30'),
  ];

  Map<String, Object?> next() => {'v': 1, 'binding': binding, 'day': day, 'page': page + 1};
}

List<List<String>> _translate(SourceSearchRequest request, DateTime today) {
  final query = <List<String>>[];
  if (request.query != null) query.add(['search', request.query!]);
  for (final id in [
    'types',
    'genres',
    'categories',
    'status',
    'age_limit',
    'count_chapters',
    'rating',
    'issue_year',
    'last_chapter_uploaded',
  ]) {
    final value = request.values[id];
    if (value is MultiChoiceValue) {
      for (final option in value.included) {
        query.add([id, option]);
      }
      for (final option in value.excluded) {
        query.add(['exclude_$id', option]);
      }
      if ((id == 'genres' || id == 'categories') &&
          value.positiveMode == PositiveMatchMode.any &&
          value.included.isNotEmpty) {
        query.add(['unstrict_search_fields', id]);
      }
    }
    if (value is RangeValue) {
      if (id == 'last_chapter_uploaded') {
        // An older maximum age is a lower date bound, not an upper one.
        if (value.max != null) {
          final lower = today.subtract(Duration(days: value.max!.toInt()));
          if (lower.year < 1) throw const SourceInvalidRequestException();
          query.add(['${id}_gte', _date(lower)]);
        }
        if (value.min != null) {
          final upper = today.subtract(Duration(days: value.min!.toInt()));
          if (upper.year < 1) throw const SourceInvalidRequestException();
          query.add(['${id}_lte', _date(upper)]);
        }
      } else {
        if (value.min != null) {
          query.add([
            '${id}_gte',
            if (id == 'rating') '${value.min}' else '${value.min!.toInt()}',
          ]);
        }
        if (value.max != null) {
          query.add([
            '${id}_lte',
            if (id == 'rating') '${value.max}' else '${value.max!.toInt()}',
          ]);
        }
      }
    }
  }
  final sort = request.sort;
  if (sort != null) {
    query.add([
      'ordering',
      '${sort.direction == SourceSortDirection.descending ? '-' : ''}${sort.id}',
    ]);
  }
  return query;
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
    final row = _object(value);
    final dir = row['dir'];
    if (dir is! String || dir.trim().isEmpty) throw const SourceTemporarilyUnavailableException();
    if (seen.add(dir)) items.add(_preview(row));
  }
  return items;
}

SourceTitlePreview _preview(Map<Object?, Object?> row) => SourceTitlePreview(
  id: SourceTitleId(row['dir']! as String),
  title: _ru(row['main_name']! as String),
  cover: _cover(row['cover']),
  status: _status(row['status']),
);

final class _TitleMappings {
  static const statuses = <String, TitleStatus>{
    '1': TitleStatus.finished,
    '2': TitleStatus.ongoing,
    '3': TitleStatus.frozen,
    '5': TitleStatus.anons,
  };
  static const types = <String, TitleType>{
    '1': TitleType.manga,
    '2': TitleType.manhwa,
    '3': TitleType.manhua,
    '7': TitleType.other,
  };
}

TitleStatus _status(Object? value) => value is Map
    ? _TitleMappings.statuses['${value['id']}'] ?? TitleStatus.unknown
    : TitleStatus.unknown;

TitleType _type(Object? value) {
  if (value is! Map) return TitleType.other;
  final id = '${value['id']}';
  return _TitleMappings.types[id] ??
      switch (id) {
        '4' || '5' => TitleType.comics,
        _ => TitleType.other,
      };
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
  final genres = <TitleGenre>{};
  final categories = <TitleCategory>{};
  if (row['genres'] is List) {
    for (final value in row['genres']! as List) {
      if (value is Map) {
        final canonical = _genreMetadata(value);
        if (canonical != null) genres.add(canonical);
      }
    }
  }
  if (row['categories'] is List) {
    for (final value in row['categories']! as List) {
      if (value is Map) {
        final canonical = _categoryMetadata(value);
        if (canonical != null) categories.add(canonical);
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
  final description = row['description'];
  return SourceTitleDetails(
    id: preview.id,
    title: preview.title,
    cover: preview.cover,
    status: preview.status,
    type: _type(row['type']),
    altNames: names.isEmpty ? {} : {LocaleTag.tryParse('ru')!: names.toList()},
    chapters: _count(row['count_chapters']),
    views: _count(row['total_views']),
    volumes: _count(row['count_volumes']),
    favorites: _count(row['count_bookmarks']),
    scoredBy: _count(row['count_rating']),
    rating: rating != null && rating.isFinite ? rating : null,
    releasedAt: year is int && year >= 1 && year <= 9999 ? DateTime.utc(year) : null,
    genres: genres.toList(),
    categories: categories.toList(),
    authors: authors.toList(),
    description: description is String && description.trim().isNotEmpty ? _ru(description) : null,
  );
}

// Site IDs, order, and exact same-family references are source-owned.
final class _SourceTaxonomy {
  static const genres = <String, List<String?>>{
    '3': ['Боевые искусства', 'martial_arts'],
    '5': ['Гарем', 'harem'],
    '6': ['Гендерная интрига', 'gender_bender'],
    '7': ['Героическое фэнтези', 'heroic_fantasy'],
    '8': ['Детектив', 'detective'],
    '9': ['Дзёсэй', 'demography_josei'],
    '10': ['Додзинси', 'doujinshi'],
    '11': ['Драма', 'drama'],
    '13': ['История', 'historical'],
    '14': ['Киберпанк', 'cyberpunk'],
    '15': ['Кодомо', 'demography_kodomo'],
    '50': ['Комедия', 'comedy'],
    '17': ['Махо-сёдзё', 'mahou_shoujo'],
    '18': ['Меха', 'mecha'],
    '19': ['Мистика', 'mystery'],
    '51': ['Мурим', 'murim'],
    '20': ['Научная фантастика', 'science_fiction'],
    '21': ['Повседневность', 'slice_of_life'],
    '22': ['Постапокалиптика', 'post_apocalyptic'],
    '23': ['Приключения', 'adventure'],
    '24': ['Психология', 'psychological'],
    '25': ['Романтика', 'romance'],
    '27': ['Сверхъестественное', 'supernatural'],
    '28': ['Сёдзё', 'demography_shoujo'],
    '29': ['Сёдзё-ай', null],
    '30': ['Сёнэн', 'demography_shounen'],
    '32': ['Спорт', 'sports'],
    '242': ['Студенты', 'student_life'],
    '33': ['Сэйнэн', 'demography_seinen'],
    '34': ['Трагедия', 'tragedy'],
    '35': ['Триллер', 'thriller'],
    '36': ['Ужасы', 'horror'],
    '37': ['Фантастика', null],
    '38': ['Фэнтези', 'fantasy'],
    '39': ['Школьники', 'school_life'],
    '2': ['Экшен', 'action'],
    '16': ['Элементы юмора', 'gag_humor'],
    '42': ['Эротика', 'erotica'],
    '40': ['Этти', 'ecchi'],
    '41': ['Юри', 'girls_love'],
  };
  static const categories = <String, List<String?>>{
    '47': ['Алхимия', 'alchemy'],
    '121': ['Амнезия', 'amnesia'],
    '48': ['Ангелы', 'angels'],
    '127': ['Аниме', 'anime'],
    '26': ['Антигерой', 'antihero'],
    '49': ['Антиутопия', 'dystopia'],
    '50': ['Апокалипсис', 'apocalypse'],
    '117': ['Аристократия', 'aristocracy'],
    '51': ['Армия', 'army'],
    '52': ['Артефакты', 'artifacts'],
    '45': ['Боги', 'gods'],
    '122': ['Бои на мечах', 'sword_fighting'],
    '54': ['Борьба за власть', 'power_struggle'],
    '55': ['Будущее', 'future'],
    '6': ['В цвете', 'colored'],
    '5': ['Веб', 'web'],
    '56': ['Вестерн', 'western'],
    '35': ['Видеоигры', 'video_game'],
    '57': ['Владыка демонов', 'demon_lord'],
    '59': ['Волшебные существа', 'magical_creatures'],
    '60': ['Воспоминания из другого мира', 'isekai_memories'],
    '41': ['Выживание', 'survival'],
    '63': ['ГГ женщина', 'female_protagonist'],
    '110': ['ГГ имба', 'overpowered_protagonist'],
    '64': ['ГГ мужчина', 'male_protagonist'],
    '123': ['ГГ не человек', 'non_human_protagonist'],
    '61': ['Геймеры', 'gamers'],
    '62': ['Гильдии', 'guilds'],
    '23': ['Горничные', 'maids'],
    '125': ['Грузовик-сан', 'truck_kun'],
    '28': ['Гяру', 'gyaru'],
    '15': ['Демоны', 'demons'],
    '67': ['Дружба', 'friendship'],
    '8': ['Ёнкома', 'yonkoma'],
    '69': ['Жестокий мир', 'cruel_world'],
    '70': ['Животные компаньоны', 'pet_companions'],
    '19': ['Зверолюди', 'beastmen'],
    '14': ['Зомби', 'zombies'],
    '73': ['Игровые элементы', 'game_elements'],
    '115': ['Исекай', 'isekai'],
    '76': ['Космос', 'space'],
    '36': ['Криминал', 'crime'],
    '16': ['Кулинария', 'cooking'],
    '18': ['Культивация', 'cultivation'],
    '108': ['Лоли', 'loli'],
    '78': ['Магическая академия', 'magic_academy'],
    '22': ['Магия', 'magic'],
    '17': ['Медицина', 'medical'],
    '79': ['Месть', 'revenge'],
    '38': ['Монстры', 'monsters'],
    '39': ['Музыка', 'music'],
    '80': ['Навыки', 'skills'],
    '81': ['Наёмники', 'mercenaries'],
    '82': ['Насилие / жестокость', 'violence'],
    '824': ['Научпоп', null],
    '83': ['Нежить', 'undead'],
    '30': ['Ниндзя', 'ninja'],
    '40': ['Обратный Гарем', 'reverse_harem'],
    '31': ['Офисные работники', 'office_workers'],
    '85': ['Пародия', 'parody'],
    '86': ['Подземелья', 'dungeons'],
    '87': ['Политика', 'politics'],
    '32': ['Полиция', 'police'],
    '43': ['Путешествия во времени', 'time_travel'],
    '88': ['Разумные расы', 'intelligent_races'],
    '68': ['Ранги силы', 'ranks_of_power'],
    '13': ['Реинкарнация', 'reincarnation'],
    '89': ['Роботы', 'robots'],
    '90': ['Рыцари', 'knights'],
    '33': ['Самураи', 'samurai'],
    '10': ['Сборник', null],
    '11': ['Сингл', 'single'],
    '91': ['Система', 'system'],
    '93': ['Скрытие личности', null],
    '94': ['Спасение мира', 'saving_the_world'],
    '25': ['Средневековье', 'medieval'],
    '92': ['Стимпанк', 'steampunk'],
    '95': ['Супер герои', 'superheroes'],
    '34': ['Традиционные игры', 'traditional_games'],
    '109': ['Тупой ГГ', 'stupid_protagonist'],
    '111': ['Умный ГГ', 'smart_protagonist'],
    '124': ['Упоротость', 'stupidity'],
    '114': ['Управление территорией', 'territory_management'],
    '126': ['Учебное заведение', 'school'],
    '96': ['Учитель / ученик', 'teacher_student'],
    '12': ['Хентай', null],
    '21': ['Хикикомори', 'hikikomori'],
    '99': ['Шантаж', 'blackmail'],
  };
}

List<ChoiceOption> _genreOptions() => [
  for (final entry in _SourceTaxonomy.genres.entries)
    if (entry.value[1] == null)
      ChoiceOption.local(id: entry.key, label: _ru(entry.value[0]!))
    else
      ChoiceOption.genre(id: entry.key, value: TitleGenre.fromId(entry.value[1]!)!),
];
List<ChoiceOption> _categoryOptions() => [
  for (final entry in _SourceTaxonomy.categories.entries)
    if (entry.value[1] == null)
      ChoiceOption.local(id: entry.key, label: _ru(entry.value[0]!))
    else
      ChoiceOption.category(id: entry.key, value: TitleCategory.fromId(entry.value[1]!)!),
];

String? _metadataId(Map<Object?, Object?> row, Map<String, List<String?>> family) {
  final definition = family['${row['id']}'];
  if (definition != null) return definition[1];
  final name = row['name'];
  if (name is String) {
    for (final entry in family.values) {
      if (entry[0]!.toLowerCase() == name.toLowerCase()) return entry[1];
    }
  }
  return null;
}

TitleGenre? _genreMetadata(Map<Object?, Object?> row) {
  final id = _metadataId(row, _SourceTaxonomy.genres);
  if (id != null) return TitleGenre.fromId(id);
  // This additional remote metadata concept is not a selectable schema option.
  if (row['name'] == 'Боевик') return TitleGenre.action;
  return null;
}

TitleCategory? _categoryMetadata(Map<Object?, Object?> row) {
  final id = _metadataId(row, _SourceTaxonomy.categories);
  return id == null ? null : TitleCategory.fromId(id);
}
