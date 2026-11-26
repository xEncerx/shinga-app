import 'dart:collection';

import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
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

  test('native metadata enforces field-specific byte and integer limits', () {
    SourceTitleDetails details({
      LocalizedText? title,
      LocalizedText? description,
      List<String> altNames = const [],
      List<String> authors = const [],
      int? chapters,
    }) => SourceTitleDetails(
      id: SourceTitleId('id'),
      title: title ?? _text('Title'),
      cover: null,
      description: description,
      altNames: altNames,
      authors: authors,
      chapters: chapters,
    );

    expect(() => details(chapters: 9007199254740991), returnsNormally);
    expect(() => details(chapters: 9007199254740992), throwsArgumentError);
    expect(() => details(title: _text('é' * 2049)), throwsArgumentError);
    expect(() => details(description: _text('x' * 65536)), returnsNormally);
    expect(() => details(description: _text('x' * 65537)), throwsArgumentError);
    expect(() => details(altNames: [' ']), throwsArgumentError);
    expect(() => details(authors: ['é' * 2049]), throwsArgumentError);
    expect(
      () => SourceCover(originalUrl: Uri.parse('https://example.test/${'x' * 4096}')),
      throwsArgumentError,
    );
  });

  test('title identifiers and metadata values retain their native boundaries', () {
    for (final value in ['a' * 1024, 'é' * 512]) {
      expect(SourceTitleId(value).value, value);
    }
    for (final value in ['a' * 1025, '${'é' * 512}a', ' ']) {
      expect(() => SourceTitleId(value), throwsArgumentError);
    }
    SourceTitleDetails details({int? scoredBy, double? rating, DateTime? releasedAt}) =>
        SourceTitleDetails(
          id: SourceTitleId('id'),
          title: _text('Title'),
          cover: null,
          scoredBy: scoredBy,
          rating: rating,
          releasedAt: releasedAt,
        );
    expect(details(scoredBy: 9007199254740991).scoredBy, 9007199254740991);
    expect(() => details(scoredBy: 9007199254740992), throwsArgumentError);
    expect(() => details(scoredBy: -1), throwsArgumentError);
    for (final value in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => details(rating: value), throwsArgumentError);
    }
    final released = DateTime.utc(2020, 2, 29);
    expect(details(rating: 4.5, releasedAt: released).releasedAt, released);
  });

  test('title identity is unique within a page or home section, not across sections', () {
    final preview = SourceTitlePreview(
      id: SourceTitleId('shared'),
      title: _text('Title'),
      cover: null,
    );
    SourceHomeSection section(String id, List<SourceTitlePreview> items) => SourceHomeSection(
      id: id,
      title: _text(id),
      kind: SourceHomeSectionKind.custom,
      layout: SourceHomeSectionLayout.carousel,
      items: items,
    );
    expect(() => SourceSearchResult(items: [preview, preview]), throwsArgumentError);
    expect(() => section('same', [preview, preview]), throwsArgumentError);
    final home = SourceHome([
      section('first', [preview]),
      section('second', [preview]),
    ]);
    expect(home.sections.map((value) => value.items.single.id.value), ['shared', 'shared']);
    expect(() => SourceCover(originalUrl: Uri.parse('https:/cover')), throwsArgumentError);
  });

  test('continuation JSON owns nested values and enforces its exact byte limit', () {
    final nested = <Object?>['before'];
    final continuation = <String, Object?>{'cursor': nested};
    final request = SourceSearchRequest(continuation: continuation);
    final result = SourceSearchResult(items: [], nextContinuation: continuation);
    nested[0] = 'after';
    continuation['late'] = true;
    expect(request.continuation, {
      'cursor': ['before'],
    });
    expect(result.nextContinuation, {
      'cursor': ['before'],
    });
    expect(() => (request.continuation! as Map<String, Object?>).clear(), throwsUnsupportedError);
    expect(SourceSearchRequest(continuation: 'a' * 16382).continuation, 'a' * 16382);
    expect(() => SourceSearchRequest(continuation: 'a' * 16383), throwsArgumentError);
    expect(() => SourceSearchResult(items: [], nextContinuation: 'a' * 16383), throwsArgumentError);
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
    final names = ['Original alternative', '星の別名', 'Другое имя'];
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
      altNames: names,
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
    genres.clear();
    categories.add(_text('Changed category'));
    authors[0] = 'Changed author';
    items.clear();
    sections.clear();

    expect(details.altNames, ['Original alternative', '星の別名', 'Другое имя']);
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
    expect(details.genres.clear, throwsUnsupportedError);
    expect(details.categories.clear, throwsUnsupportedError);
    expect(details.authors.clear, throwsUnsupportedError);
    expect(home.sections.clear, throwsUnsupportedError);
    expect(() => home.sections.single.items.clear(), throwsUnsupportedError);
  });
  test('metadata and home reject excessive cardinality before caller accessors', () {
    final names = _ControlledList<String>(65);
    final authors = _ControlledList<String>(65);
    final genres = _ControlledList<LocalizedText>(1001);
    final categories = _ControlledList<LocalizedText>(1001);
    final items = _ControlledList<SourceTitlePreview>(101);
    final sections = _ControlledList<SourceHomeSection>(33);
    for (final construct in <void Function()>[
      () => _details(altNames: names),
      () => _details(authors: authors),
      () => _details(genres: genres),
      () => _details(categories: categories),
      () => _homeSection(items),
      () => SourceHome(sections),
    ]) {
      expect(construct, throwsArgumentError);
    }
    expect([
      names.reads,
      authors.reads,
      genres.reads,
      categories.reads,
      items.reads,
      sections.reads,
    ], everyElement(0));
  });

  test('flat names reject impossible lengths, duplicates and capture mutation', () {
    final negative = _ControlledList<String>(-1);
    expect(() => _details(altNames: negative), throwsArgumentError);
    expect(negative.reads, 0);
    expect(() => _details(altNames: ['same', 'same']), throwsArgumentError);
    final names = _ControlledList<String>(1, first: 'first', grows: true);
    expect(() => _details(altNames: names), throwsArgumentError);
    expect(names.reads, 1);
    final maximum = List.generate(64, (index) => 'Alias $index');
    expect(_details(altNames: maximum).altNames, maximum);
    expect(_details().altNames, isEmpty);
    expect(() => _details().altNames.add('new'), throwsUnsupportedError);
  });

  test('captured metadata does not revisit caller-owned getters', () {
    final names = _ControlledList<String>(1, first: 'first');
    final details = _details(altNames: names);
    expect(details.altNames, ['first']);
    expect(details.altNames, ['first']);
    expect(names.reads, 1);
    expect(() => details.altNames[0] = 'replacement', throwsUnsupportedError);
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
  List<String> altNames = const [],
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
