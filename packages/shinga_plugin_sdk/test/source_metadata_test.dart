import 'dart:convert';
import 'package:plugin_protocol/plugin_limits.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  test('sparse metadata defaults encode required collections without invented labels', () {
    final details = SourceTitleDetails(
      id: SourceTitleId('title'),
      title: _label('Title'),
      cover: null,
    );
    final wire = SourceApiV1Codec.encodeTitleDetails(details);
    expect(wire, _minimum());
    expect(details.status, isNull);
    expect(details.type, isNull);
    expect(details.genres.clear, throwsUnsupportedError);
    expect(details.categories.clear, throwsUnsupportedError);
    for (final raw in [
      _minimum(),
      {..._minimum(), 'status': null, 'type': null},
    ]) {
      expect(SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw), _minimum());
      expect(
        SourceApiV1Codec.encodeTitleDetails(SourceApiV1Codec.decodeTitleDetails(raw)),
        _minimum(),
      );
    }
    final preview = SourceTitlePreview(
      id: SourceTitleId('title'),
      title: _label('Title'),
      cover: null,
    );
    final page = SourceApiV1Codec.encodeSearchResult(SourceSearchResult(items: [preview]));
    expect((page['items']! as List).single, {
      'id': 'title',
      'title': {'ru': 'Title'},
      'cover': null,
    });
    expect(
      SourceApiV1Codec.decodeSearchResult({
        'items': [
          {...((page['items']! as List).single as Map), 'status': null},
        ],
      }).items.single.status,
      isNull,
    );
  });

  test('legacy enum strings and malformed labels fail across raw consumer paths', () {
    final malformed = <Object?>[
      'ongoing',
      <String, Object?>{},
      {'ru': ' '},
      {'bad_locale!': 'Label'},
      {'ru': 1},
      {'en': 'First', 'EN': 'Collision'},
    ];
    for (final key in ['status', 'type']) {
      for (final value in malformed) {
        _reject({..._minimum(), key: value});
      }
    }
    for (final key in ['genres', 'categories']) {
      final missing = _minimum()..remove(key);
      _reject(missing);
      for (final value in <Object?>[
        null,
        'action',
        ['action'],
        ...malformed.map((item) => [item]),
      ]) {
        _reject({..._minimum(), key: value});
      }
    }
    for (final value in malformed) {
      expect(
        () => SourceApiV1Codec.decodeSearchResult({
          'items': [
            {
              'id': 'title',
              'title': {'ru': 'Title'},
              'cover': null,
              'status': value,
            },
          ],
        }),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    }
  });

  test(
    'metadata and options enforce the same UTF8 and locale boundaries at construction and wire',
    () {
      for (final text in ['a' * 4096, 'é' * 2048, '"\\\n' * 1365 + 'x']) {
        final label = _label(text);
        for (final construct in _constructors(label)) {
          expect(construct, returnsNormally);
        }
        final raw = {
          ..._minimum(),
          'status': {'ru': text},
          'type': {'ru': text},
          'genres': [
            {'ru': text},
          ],
          'categories': [
            {'ru': text},
          ],
        };
        expect(SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw), raw);
        expect(SourceApiV1Codec.encodeTitleDetails(SourceApiV1Codec.decodeTitleDetails(raw)), raw);
      }
      for (final text in ['a' * 4097, '${'é' * 2048}a']) {
        final label = _label(text);
        for (final construct in _constructors(label)) {
          expect(construct, throwsArgumentError);
        }
        for (final key in ['status', 'type', 'genres', 'categories']) {
          _reject({
            ..._minimum(),
            key: key == 'genres' || key == 'categories'
                ? [
                    {'ru': text},
                  ]
                : {'ru': text},
          });
        }
      }
      for (final count in [32, 33]) {
        final values = {for (var index = 0; index < count; index++) _locale(index): 'Label'};
        final label = LocalizedText(values);
        for (final construct in _constructors(label)) {
          expect(construct, count == 32 ? returnsNormally : throwsArgumentError);
        }
        final raw = {
          ..._minimum(),
          'status': {for (final entry in values.entries) entry.key.value: entry.value},
        };
        if (count == 32) {
          expect(SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw), raw);
        } else {
          _reject(raw);
        }
        final option = _optionSchema({
          for (final entry in values.entries) entry.key.value: entry.value,
        });
        expect(
          () => SourceApiV1Codec.decodeSearchSchema(option),
          count == 32 ? returnsNormally : throwsA(isA<SourceApiV1CodecException>()),
        );
      }
      expect(
        () => SourceApiV1Codec.decodeSearchSchema(_optionSchema({'ru': 'a' * 4097})),
        throwsA(isA<SourceApiV1CodecException>()),
      );
    },
  );

  test('ordered repeated labels own mutable inputs and retain existing locale fallback', () {
    final values = {LocaleTag.tryParse('ru')!: 'Неизвестный термин'};
    final label = LocalizedText(values);
    values.clear();
    final labels = [label, _label('Second'), label, _label('Неизвестный термин')];
    final details = SourceTitleDetails(
      id: SourceTitleId('title'),
      title: _label('Title'),
      cover: null,
      genres: labels,
      categories: labels,
    );
    labels.clear();
    final encoded = SourceApiV1Codec.encodeTitleDetails(details);
    final decoded = SourceApiV1Codec.decodeTitleDetails(encoded);
    expect(decoded.genres.map((item) => item.resolve(LocaleTag.tryParse('en')!)), [
      'Неизвестный термин',
      'Second',
      'Неизвестный термин',
      'Неизвестный термин',
    ]);
    expect(SourceApiV1Codec.encodeTitleDetails(decoded), encoded);
    expect(decoded.genres.clear, throwsUnsupportedError);
    expect(decoded.categories.clear, throwsUnsupportedError);
    expect(label.values.clear, throwsUnsupportedError);
    final fallback = LocalizedText({
      LocaleTag.tryParse('zh-Hant')!: 'Script',
      LocaleTag.tryParse('zh')!: 'Language',
      LocaleTag.tryParse('en')!: 'English',
    });
    expect(fallback.resolve(LocaleTag.tryParse('zh-Hant-TW')!), 'Script');
    expect(fallback.resolve(LocaleTag.tryParse('zh-CN')!), 'Language');
    expect(fallback.resolve(LocaleTag.tryParse('fr')!), 'English');
    expect(
      LocalizedText({
        LocaleTag.tryParse('ru')!: 'Russian',
        LocaleTag.tryParse('de')!: 'German',
      }).resolve(LocaleTag.tryParse('fr')!),
      'German',
    );
    final first = ChoiceOption(id: 'same', label: _label('Source one'));
    final second = ChoiceOption(id: 'same', label: _label('Source two'));
    expect(
      SingleChoiceField(
        id: 'field',
        label: _label('Field'),
        options: [first],
      ).options.single.label.values.values.single,
      'Source one',
    );
    expect(
      SingleChoiceField(
        id: 'field',
        label: _label('Field'),
        options: [second],
      ).options.single.label.values.values.single,
      'Source two',
    );
  });

  test('metadata collection1000 admits repetitions and1001 fails without widening budgets', () {
    final label = _label('Repeated');
    for (final key in ['genres', 'categories']) {
      final labels = List<LocalizedText>.filled(1000, label, growable: true);
      final details = SourceTitleDetails(
        id: SourceTitleId('title'),
        title: _label('Title'),
        cover: null,
        genres: key == 'genres' ? labels : [],
        categories: key == 'categories' ? labels : [],
      );
      expect(SourceApiV1Codec.encodeTitleDetails(details)[key]! as List, hasLength(1000));
      final raw = {
        ..._minimum(),
        key: List<Object?>.filled(1000, {'ru': 'Repeated'}),
      };
      expect(SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw), raw);
      labels.add(label);
      expect(
        () => SourceTitleDetails(
          id: SourceTitleId('title'),
          title: _label('Title'),
          cover: null,
          genres: key == 'genres' ? labels : [],
          categories: key == 'categories' ? labels : [],
        ),
        throwsArgumentError,
      );
      _reject({
        ...raw,
        key: List<Object?>.filled(1001, {'ru': 'Repeated'}),
      });
    }
  });

  test('localized subtrees report independent bytes nodes depth and aggregate exact/+1', () {
    final raw = {
      ..._minimum(),
      'genres': List<Object?>.filled(1000, {
        for (var index = 0; index < 8; index++) _locale(index).value: 'x',
      }),
      'categories': List<Object?>.filled(495, {'ru': 'x'}),
      'chapters': 1,
    };
    expect(_nodes(raw), 10000);
    final canonical = SourceApiV1Codec.canonicalizeMethodResult('getTitle', raw);
    final details = SourceApiV1Codec.decodeTitleDetails(raw);
    final encoded = SourceApiV1Codec.encodeTitleDetails(details);
    expect(encoded, raw);
    for (final value in [canonical, encoded]) {
      final metrics = const BoundedJsonCodec(
        maxBytes: 262121,
        hardMaxBytes: 262144,
        maxContainerDepth: 31,
      ).measure(value);
      expect(metrics.nodes, 10000);
      expect(metrics.serializedBytes, utf8.encode(jsonEncode(raw)).length);
      expect(metrics.maxContainerDepth, 2);
    }
    _reject({...raw, 'views': 1});
    expect(
      () => SourceApiV1Codec.encodeTitleDetails(
        SourceTitleDetails(
          id: details.id,
          title: details.title,
          cover: details.cover,
          genres: details.genres,
          categories: details.categories,
          chapters: 1,
          views: 1,
        ),
      ),
      throwsA(isA<SourceApiV1CodecException>()),
    );
    final exactNull = {...raw}..remove('chapters');
    exactNull['status'] = null;
    expect(_nodes(exactNull), 10000);
    expect(
      SourceApiV1Codec.canonicalizeMethodResult('getTitle', exactNull),
      {...raw}..remove('chapters'),
    );
    _reject({...exactNull, 'type': null});
  });
}

LocalizedText _label(String value) => LocalizedText({LocaleTag.tryParse('ru')!: value});
LocaleTag _locale(int index) => LocaleTag.tryParse(
  'en-${String.fromCharCode(65 + index ~/ 26)}${String.fromCharCode(65 + index % 26)}',
)!;
Map<String, Object?> _minimum() => {
  'id': 'title',
  'title': {'ru': 'Title'},
  'cover': null,
  'altNames': <String, Object?>{},
  'genres': <Object?>[],
  'categories': <Object?>[],
  'authors': <Object?>[],
};
Iterable<void Function()> _constructors(LocalizedText label) => [
  () => SourceTitlePreview(
    id: SourceTitleId('title'),
    title: _label('Title'),
    cover: null,
    status: label,
  ),
  () => SourceTitleDetails(
    id: SourceTitleId('title'),
    title: _label('Title'),
    cover: null,
    status: label,
  ),
  () => SourceTitleDetails(
    id: SourceTitleId('title'),
    title: _label('Title'),
    cover: null,
    type: label,
  ),
  () => SourceTitleDetails(
    id: SourceTitleId('title'),
    title: _label('Title'),
    cover: null,
    genres: [label],
  ),
  () => SourceTitleDetails(
    id: SourceTitleId('title'),
    title: _label('Title'),
    cover: null,
    categories: [label],
  ),
  () => ChoiceOption(id: 'option', label: label),
];
Map<String, Object?> _optionSchema(Map<String, Object?> label) => {
  'sections': [
    {
      'id': 's',
      'label': {'ru': 'Section'},
      'kind': 'basic',
      'fields': [
        {
          'id': 'field',
          'label': {'ru': 'Field'},
          'kind': 'singleChoice',
          'options': [
            {'id': 'option', 'label': label},
          ],
        },
      ],
    },
  ],
  'sorts': <Object?>[],
};
void _reject(Object? value) {
  for (final read in <Object? Function(Object?)>[
    SourceApiV1Codec.decodeTitleDetails,
    (value) => SourceApiV1Codec.canonicalizeMethodResult('getTitle', value),
  ]) {
    expect(() => read(value), throwsA(isA<SourceApiV1CodecException>()));
  }
}

int _nodes(Object? value) => value is Map
    ? 1 + value.values.fold<int>(0, (count, child) => count + _nodes(child))
    : value is List
    ? 1 + value.fold<int>(0, (count, child) => count + _nodes(child))
    : 1;
