import 'dart:collection';

import 'package:plugin_protocol/plugin_http.dart';
import 'package:shinga_plugin_sdk/native_runtime.dart';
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

  test('oversized form and query reject before reading fields or dispatching', () {
    final fields = _UnreadableFields();
    expect(() => SourceHttpBody.form(fields), throwsA(isA<SourceHttpException>()));
    var dispatched = false;
    final context = createNativeSourceContext((operation, payload) {
      if (operation == 'runtime.info') {
        return {'platform': 'windows', 'locale': 'en', 'capabilities': <Object?>[]};
      }
      dispatched = true;
      return null;
    });
    expect(
      () => context.http.request(
        method: 'GET',
        url: Uri.parse('https://example.com'),
        responseKind: SourceHttpResponseKind.text,
        query: fields,
      ),
      throwsA(isA<SourceHttpException>()),
    );
    expect(fields.reads, 0);
    expect(dispatched, isFalse);
  });
}

final class _UnreadableFields extends ListBase<SourceHttpField> {
  int reads = 0;
  @override
  int get length => 1001;
  @override
  set length(int value) => throw UnsupportedError('fixture');
  @override
  SourceHttpField operator [](int index) {
    reads++;
    throw StateError('Oversized fields must not be read.');
  }

  @override
  void operator []=(int index, SourceHttpField value) => throw UnsupportedError('fixture');
}
