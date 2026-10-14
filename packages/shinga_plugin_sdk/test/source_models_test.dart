import 'dart:collection';

import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  test('public value constructors enforce release-time invariants', () {
    expect(() => SourceTitleId(' '), throwsArgumentError);
    expect(
      () => SourceCover(originalUrl: Uri.parse('file:///secret')),
      throwsArgumentError,
    );
    expect(
      () => RangeValue(min: 2, max: 1),
      throwsArgumentError,
    );
    expect(
      () => RangeValue(min: double.nan, max: 1),
      throwsArgumentError,
    );
    expect(
      () => SourceTitleDetails(
        id: SourceTitleId('id'),
        title: _text('Title'),
        cover: null,
        status: _text('Ongoing'),
        type: _text('Manga'),
        chapters: -1,
      ),
      throwsArgumentError,
    );
  });

  test('arbitrary JSON rejects cycles and oversized containers before traversal', () {
    final cyclic = <Object?>[];
    cyclic.add(cyclic);
    final unreadable = _UnreadableWideList();

    expect(
      () => SourceSearchRequest(continuation: cyclic),
      throwsArgumentError,
    );
    expect(
      () => SourceSearchRequest(continuation: unreadable),
      throwsArgumentError,
    );
    expect(unreadable.reads, 0);
  });

  test('oversized search pages reject before reading or copying caller items', () {
    final unreadable = _UnreadablePreviewList();

    expect(() => SourceSearchResult(items: unreadable), throwsArgumentError);
    expect(unreadable.reads, 0);
  });

  test('completed metadata and home retain nested caller snapshots', () {
    final locale = LocaleTag.tryParse('en')!;
    final names = ['Original alternative'];
    final alternatives = {locale: names};
    final genre = _text('A provider genre');
    final genres = [genre, genre, _text('A provider genre')];
    final categories = <LocalizedText>[];
    final authors = ['Original author'];
    final details = SourceTitleDetails(
      id: SourceTitleId('owned'),
      title: _text('Original title'),
      cover: null,
      status: _text('Ongoing'),
      type: _text('Manga'),
      altNames: alternatives,
      genres: genres,
      categories: categories,
      authors: authors,
    );
    final preview = SourceTitlePreview(
      id: SourceTitleId('owned'),
      title: _text('Original title'),
      cover: null,
      status: _text('Ongoing'),
    );
    final items = [preview];
    final section = SourceHomeSection(
      id: 'original-section',
      title: _text('Original section'),
      kind: SourceHomeSectionKind.latest,
      layout: SourceHomeSectionLayout.carousel,
      items: items,
    );
    final sections = [section];
    final home = SourceHome(sections);

    names[0] = 'Changed alternative';
    alternatives.clear();
    genres.clear();
    categories.add(_text('Changed category'));
    authors[0] = 'Changed author';
    items.clear();
    sections.clear();

    expect(details.altNames, {
      locale: ['Original alternative'],
    });
    expect(details.genres.map((label) => label.resolve(locale)), [
      'A provider genre',
      'A provider genre',
      'A provider genre',
    ]);
    expect(details.categories, isEmpty);
    expect(details.authors, ['Original author']);
    expect(home.sections.single.id, 'original-section');
    expect(home.sections.single.items.single.id.value, 'owned');
    expect(details.altNames.clear, throwsUnsupportedError);
    expect(() => details.altNames[locale]!.clear(), throwsUnsupportedError);
    expect(details.genres.clear, throwsUnsupportedError);
    expect(details.categories.clear, throwsUnsupportedError);
    expect(details.authors.clear, throwsUnsupportedError);
    expect(home.sections.clear, throwsUnsupportedError);
    expect(() => home.sections.single.items.clear(), throwsUnsupportedError);
  });
  test('metadata and home reject excessive cardinality before caller accessors', () {
    final locales = _AlternativeMap(33, const []);
    final names = _ControlledList<String>(65);
    final authors = _ControlledList<String>(65);
    final genres = _ControlledList<LocalizedText>(1001);
    final categories = _ControlledList<LocalizedText>(1001);
    final items = _ControlledList<SourceTitlePreview>(101);
    final sections = _ControlledList<SourceHomeSection>(33);
    final locale = LocaleTag.tryParse('en')!;
    for (final construct in <void Function()>[
      () => _details(altNames: locales),
      () => _details(altNames: {locale: names}),
      () => _details(authors: authors),
      () => _details(genres: genres),
      () => _details(categories: categories),
      () => _homeSection(items),
      () => SourceHome(sections),
    ]) {
      expect(construct, throwsArgumentError);
    }
    expect(locales.entryReads, 0);
    expect([
      names.reads,
      authors.reads,
      genres.reads,
      categories.reads,
      items.reads,
      sections.reads,
    ], everyElement(0));
  });

  test('deep names reject impossible or changing maps and duplicate locale streams', () {
    final locale = LocaleTag.tryParse('en')!;
    final negative = _AlternativeMap(-1, const []);
    expect(() => _details(altNames: negative), throwsArgumentError);
    expect(negative.entryReads, 0);
    final unreadable = _ControlledList<String>(1);
    final duplicate = _AlternativeMap(2, [
      MapEntry(locale, ['first']),
      MapEntry(locale, unreadable),
    ]);
    expect(() => _details(altNames: duplicate), throwsArgumentError);
    expect(unreadable.reads, 0);
    final changed = _AlternativeMap(1, [
      MapEntry(locale, ['first']),
    ], changes: true);
    expect(() => _details(altNames: changed), throwsArgumentError);
    final short = _AlternativeMap(2, [
      MapEntry(locale, ['first']),
    ]);
    expect(() => _details(altNames: short), throwsArgumentError);
    final names = _ControlledList<String>(1, first: 'first', grows: true);
    expect(() => _details(altNames: {locale: names}), throwsArgumentError);
    expect(names.reads, 1);
  });

  test('one-shot metadata getters are not revisited by encoding or exposed reads', () {
    final locale = LocaleTag.tryParse('en')!;
    final names = _ControlledList<String>(1, first: 'first');
    final details = _details(altNames: {locale: names});
    expect(details.altNames[locale], ['first']);
    expect(details.altNames[locale], ['first']);
    expect(SourceApiV1Codec.encodeTitleDetails(details)['altNames'], {
      'en': ['first'],
    });
    expect(names.reads, 1);
    expect(() => details.altNames[locale]![0] = 'replacement', throwsUnsupportedError);
    expect(() => details.altNames[locale] = ['replacement'], throwsUnsupportedError);
  });
}

LocalizedText _text(String value) {
  return LocalizedText({LocaleTag.tryParse('en')!: value});
}

final class _UnreadableWideList extends ListBase<Object?> {
  int reads = 0;

  @override
  int get length => 1001;

  @override
  set length(int value) => throw UnsupportedError('immutable fixture');

  @override
  Object? operator [](int index) {
    reads += 1;
    throw StateError('Oversized input must reject before reading elements.');
  }

  @override
  void operator []=(int index, Object? value) {
    throw UnsupportedError('immutable fixture');
  }
}

final class _UnreadablePreviewList extends ListBase<SourceTitlePreview> {
  int reads = 0;

  @override
  int get length => 101;

  @override
  set length(int value) => throw UnsupportedError('immutable fixture');

  @override
  SourceTitlePreview operator [](int index) {
    reads += 1;
    throw StateError('Oversized input must reject before reading elements.');
  }

  @override
  void operator []=(int index, SourceTitlePreview value) {
    throw UnsupportedError('immutable fixture');
  }
}

SourceTitleDetails _details({
  Map<LocaleTag, List<String>> altNames = const {},
  List<String> authors = const [],
  List<LocalizedText> genres = const [],
  List<LocalizedText> categories = const [],
}) => SourceTitleDetails(
  id: SourceTitleId('owned'),
  title: _text('Title'),
  cover: null,
  status: _text('Ongoing'),
  type: _text('Manga'),
  altNames: altNames,
  authors: authors,
  genres: genres,
  categories: categories,
);

SourceHomeSection _homeSection(List<SourceTitlePreview> items) => SourceHomeSection(
  id: 'section',
  title: _text('Section'),
  kind: SourceHomeSectionKind.latest,
  layout: SourceHomeSectionLayout.carousel,
  items: items,
);

final class _ControlledList<T> extends ListBase<T> {
  _ControlledList(this.count, {T? first, this.grows = false}) : _element = first;
  final int count;
  final T? _element;
  final bool grows;
  int reads = 0;
  @override
  int get length => grows && reads > 0 ? count + 1 : count;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  T operator [](int index) {
    reads++;
    if (reads > 1 || _element == null) throw StateError('Unexpected element access.');
    return _element as T;
  }

  @override
  void operator []=(int index, T value) => throw UnsupportedError('fixture');
}

final class _AlternativeMap extends MapBase<LocaleTag, List<String>> {
  _AlternativeMap(this.count, this.stream, {this.changes = false});
  final int count;
  final List<MapEntry<LocaleTag, List<String>>> stream;
  final bool changes;
  int entryReads = 0;
  @override
  int get length => changes && entryReads > 0 ? count + 1 : count;
  @override
  Iterable<MapEntry<LocaleTag, List<String>>> get entries {
    entryReads++;
    if (count < 0 || count > 32) throw StateError('Unexpected entry access.');
    return stream;
  }

  @override
  Iterable<LocaleTag> get keys => throw StateError('Use the declared entry stream.');
  @override
  List<String>? operator [](Object? key) => throw StateError('Unexpected lookup.');
  @override
  void operator []=(LocaleTag key, List<String> value) => throw UnsupportedError('fixture');
  @override
  void clear() => throw UnsupportedError('fixture');
  @override
  List<String>? remove(Object? key) => throw UnsupportedError('fixture');
}
