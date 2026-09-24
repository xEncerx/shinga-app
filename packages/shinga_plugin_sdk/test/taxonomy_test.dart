import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:shinga_plugin_sdk/source_api_v1_codec.dart';
import 'package:test/test.dart';

void main() {
  test('future taxonomy values degrade or disappear without changing known values', () {
    final details = SourceApiV1Codec.decodeTitleDetails(<String, Object?>{
      'id': 'title-1',
      'title': <String, Object?>{'en': 'Title'},
      'cover': null,
      'status': 'future_status',
      'type': 'future_type',
      'altNames': <String, Object?>{},
      'genres': <Object?>['future_genre', 'action'],
      'categories': <Object?>['future_category', 'full_color'],
      'authors': <Object?>[],
    });

    expect(details.status, TitleStatus.unknown);
    expect(details.type, TitleType.other);
    expect(details.genres, [TitleGenre.action]);
    expect(details.categories, [TitleCategory.fullColor]);
  });

  test('degraded taxonomy duplicates fail closed at the host boundary', () {
    expect(
      () => SourceApiV1Codec.canonicalizeMethodResult('getSearchSchema', <String, Object?>{
        'types': <Object?>['future_type', 'other'],
        'statuses': <Object?>[],
        'genres': <Object?>[],
        'categories': <Object?>[],
        'sorts': <Object?>[],
        'customFilters': <Object?>[],
      }),
      throwsA(
        isA<SourceApiV1CodecException>().having(
          (error) => error.code,
          'code',
          'types.duplicate',
        ),
      ),
    );
  });
}
