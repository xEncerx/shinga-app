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
      () => SourceIntRange(min: 2, max: 1),
      throwsArgumentError,
    );
    expect(
      () => SourceNumberRange(min: double.nan, max: 1),
      throwsArgumentError,
    );
    expect(
      () => SourceTitleDetails(
        id: SourceTitleId('id'),
        title: _text('Title'),
        cover: null,
        status: TitleStatus.ongoing,
        type: TitleType.manga,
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
