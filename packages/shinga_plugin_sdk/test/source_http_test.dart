import 'package:plugin_protocol/plugin_http.dart';
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
import 'package:test/test.dart';

void main() {
  test('JSON bodies deeply retain their construction-time ownership', () {
    final value = <String, Object?>{
      'nested': <Object?>[1, null],
    };
    final body = SourceHttpBody.json(value) as SourceHttpJsonBody;
    (value['nested']! as List<Object?>).add(3);
    expect(body.value, {
      'nested': [1, null],
    });
    expect(
      () => ((body.value! as Map<String, Object?>)['nested']! as List<Object?>).clear(),
      throwsUnsupportedError,
    );
  });

  test('safe error domain is closed and does not accept native diagnostic strings', () {
    for (final code in PluginHttpErrorCode.values) {
      expect(SourceHttpException(code.id).code, code.id);
    }
    expect(() => SourceHttpException('SocketException(host and credentials)'), throwsArgumentError);
  });

  test('form bodies preserve repeated ordered fields independently of caller mutation', () {
    final fields = [const SourceHttpField('name', 'one'), const SourceHttpField('name', 'two')];
    final form = SourceHttpBody.form(fields) as SourceHttpFormBody;
    fields.clear();
    expect(form.fields.map((field) => field.value), ['one', 'two']);
    expect(form.fields.clear, throwsUnsupportedError);
  });
}
