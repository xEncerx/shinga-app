import 'package:shinga_plugin_sdk/native_runtime.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('settings use the requested type and expose owned immutable lists', () async {
    final values = <String>['one'];
    final calls = <Object?>[];
    final context = createNativeSourceContext((operation, payload) {
      if (operation == 'runtime.info') {
        return {'platform': 'windows', 'locale': 'en', 'capabilities': <String>[]};
      }
      calls.add(payload);
      return {'value': values};
    });
    final result = await context.settings.get<List<String>>('tags');
    expect(calls, [
      {'id': 'tags', 'type': 'List<String>'},
    ]);
    values.add('two');
    expect(result, ['one']);
    expect(() => result!.add('three'), throwsUnsupportedError);
  });

  test('settings preserve host rejection for unknown and wrong-type requests', () async {
    final context = createNativeSourceContext((operation, payload) {
      if (operation == 'runtime.info') {
        return {'platform': 'windows', 'locale': 'en', 'capabilities': <String>[]};
      }
      final request = payload! as Map<String, Object?>;
      if (request['id'] == 'missing') return {'code': 'settings.unknown_id'};
      return {'code': 'settings.invalid_type'};
    });
    await expectLater(
      context.settings.get<int>('missing'),
      throwsA(
        isA<SourceSettingsException>().having((error) => error.code, 'code', 'settings.unknown_id'),
      ),
    );
    await expectLater(
      context.settings.get<int>('declared'),
      throwsA(
        isA<SourceSettingsException>().having(
          (error) => error.code,
          'code',
          'settings.invalid_type',
        ),
      ),
    );
  });
}
