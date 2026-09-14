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

  test('search JSON values are deeply owned once by the model', () {
    final continuation = <String, Object?>{
      'pages': <Object?>[
        <String, Object?>{'cursor': 'before'},
      ],
    };
    final request = SourceSearchRequest(continuation: continuation);
    (continuation['pages']! as List<Object?>).clear();

    expect(request.continuation, {
      'pages': [
        {'cursor': 'before'},
      ],
    });
    expect(
      () => (request.continuation! as Map<String, Object?>)['late'] = true,
      throwsUnsupportedError,
    );
  });

  test('arbitrary JSON rejects cycles and oversized containers before copying', () {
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

  test('SourceContext is an empty singleton inherited by providers', () {
    final provider = _Provider();

    expect(identical(provider.context, provider.context), isTrue);
  });
}

LocalizedText _text(String value) {
  return LocalizedText({LocaleTag.tryParse('en')!: value});
}

final class _Provider extends SourceProviderBase {
  @override
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();

  @override
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async {
    throw const SourceNotFoundException();
  }

  @override
  Future<SourceSearchResult> search(SourceSearchRequest request) async {
    return SourceSearchResult(items: const []);
  }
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
