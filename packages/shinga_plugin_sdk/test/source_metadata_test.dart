import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga_plugin_sdk/native_runtime.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('sparse metadata defaults retain immutable collections without invented labels', () {
    final details = SourceTitleDetails(
      id: SourceTitleId('title'),
      title: _label('Title'),
      cover: null,
    );
    expect(details.status, isNull);
    expect(details.type, isNull);
    expect(details.altNames, isEmpty);
    expect(details.genres, isEmpty);
    expect(details.categories, isEmpty);
    expect(details.authors, isEmpty);
    expect(details.genres.clear, throwsUnsupportedError);
    expect(details.categories.clear, throwsUnsupportedError);
    final preview = SourceTitlePreview(
      id: SourceTitleId('title'),
      title: _label('Title'),
      cover: null,
    );
    expect(SourceSearchResult(items: [preview]).items.single.status, isNull);
  });

  test('malformed localized text cannot enter native metadata', () {
    expect(() => LocalizedText({}), throwsArgumentError);
    expect(() => _label(' '), throwsArgumentError);
    expect(LocaleTag.tryParse('bad_locale!'), isNull);
    expect(LocaleTag.tryParse('en-US'), LocaleTag.tryParse('en-us'));
  });

  test(
    'metadata and options enforce the same UTF8 and locale boundaries at construction',
    () {
      for (final text in ['a' * 4096, 'é' * 2048, '"\\\n' * 1365 + 'x']) {
        final label = _label(text);
        for (final construct in _constructors(label)) {
          expect(construct, returnsNormally);
        }
        expect(label.resolve(LocaleTag.tryParse('ru')!), text);
      }
      for (final text in ['a' * 4097, '${'é' * 2048}a']) {
        final label = _label(text);
        for (final construct in _constructors(label)) {
          expect(construct, throwsArgumentError);
        }
        expect(() => ChoiceOption(id: 'option', label: label), throwsArgumentError);
      }
      for (final count in [32, 33]) {
        final values = {for (var index = 0; index < count; index++) _locale(index): 'Label'};
        final label = LocalizedText(values);
        for (final construct in _constructors(label)) {
          expect(construct, count == 32 ? returnsNormally : throwsArgumentError);
        }
        expect(
          () => ChoiceOption(id: 'option', label: label),
          count == 32 ? returnsNormally : throwsArgumentError,
        );
      }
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
    expect(details.genres.map((item) => item.resolve(LocaleTag.tryParse('en')!)), [
      'Неизвестный термин',
      'Second',
      'Неизвестный термин',
      'Неизвестный термин',
    ]);
    expect(details.genres.clear, throwsUnsupportedError);
    expect(details.categories.clear, throwsUnsupportedError);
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
      expect(key == 'genres' ? details.genres : details.categories, hasLength(1000));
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
      expect(key == 'genres' ? details.genres : details.categories, hasLength(1000));
    }
  });

  test('native localized subtrees use one aggregate accounting budget', () {
    final details = SourceTitleDetails(
      id: SourceTitleId('title'),
      title: _label('Title'),
      cover: null,
      genres: List.generate(
        32,
        (_) => LocalizedText({
          for (var index = 0; index < 8; index++) _locale(index): 'x',
        }),
      ),
      categories: List.generate(32, (_) => _label('x')),
    );
    final charge = const BoundedNativeGraph(
      maxBytes: 1000000,
    ).measure(details, visitSourceNativeGraph);
    expect(charge, greaterThan(0));
    expect(BoundedNativeGraph(maxBytes: charge).measure(details, visitSourceNativeGraph), charge);
    expect(
      () => BoundedNativeGraph(maxBytes: charge - 1).measure(details, visitSourceNativeGraph),
      throwsA(isA<PluginProtocolException>()),
    );
  });

  test('native search schema is rejected when its combined graph exceeds the node budget', () {
    final options = List.generate(
      1000,
      (index) => ChoiceOption(id: 'option$index', label: _label('Option')),
    );
    final schema = SourceSearchSchema(
      sections: [
        SearchSection(
          id: 'section',
          label: _label('Section'),
          kind: SearchSectionKind.basic,
          fields: [
            for (var index = 0; index < 12; index++)
              SingleChoiceField(id: 'field$index', label: _label('Field'), options: options),
          ],
        ),
      ],
    );
    expect(
      () => const BoundedNativeGraph(maxBytes: 100000000).measure(schema, visitSourceNativeGraph),
      throwsA(isA<PluginProtocolException>()),
    );
  });
}

LocalizedText _label(String value) => LocalizedText({LocaleTag.tryParse('ru')!: value});
LocaleTag _locale(int index) => LocaleTag.tryParse(
  'en-${String.fromCharCode(65 + index ~/ 26)}${String.fromCharCode(65 + index % 26)}',
)!;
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
