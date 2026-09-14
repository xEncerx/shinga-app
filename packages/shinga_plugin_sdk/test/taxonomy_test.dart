import 'dart:convert';
import 'dart:io';

import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('generated strict models preserve every canonical JSON key exactly once', () async {
    final categories = await _keys('categories.json');
    final genres = await _keys('genres.json');
    final statuses = await _keys('statuses.json');
    final types = await _keys('title_types.json');

    expect(TitleCategory.values.map((value) => value.id).toSet(), categories);
    expect(TitleGenre.values.map((value) => value.id).toSet(), genres);
    expect(TitleStatus.values.map((value) => value.id).toSet(), statuses);
    expect(TitleType.values.map((value) => value.id).toSet(), types);
  });

  test('unknown IDs never degrade to another canonical value', () {
    expect(TitleCategory.fromId('future_category'), isNull);
    expect(TitleGenre.fromId('future_genre'), isNull);
    expect(TitleStatus.fromId('future_status'), isNull);
    expect(TitleType.fromId('future_type'), isNull);
  });

  test('snake case IDs generate lower camel case enum values', () {
    expect(TitleCategory.arrangedMarriage.id, 'arranged_marriage');
    expect(TitleCategory.fromId('arranged_marriage'), TitleCategory.arrangedMarriage);
  });
}

Future<Set<String>> _keys(String name) async {
  final value = jsonDecode(await File('taxonomy/$name').readAsString()) as Map<String, Object?>;
  return value.keys.toSet();
}
