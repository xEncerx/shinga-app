import 'dart:collection';

import 'package:d4rt/d4rt.dart';
import 'package:plugin_runtime_d4rt/src/d4rt_native_sdk_bridge.dart';
import 'package:shinga_plugin_sdk/native_runtime.dart';
import 'package:test/test.dart';

final class _UnreadableList extends ListBase<Object?> {
  _UnreadableList([this._length = 1001]);
  final int _length;
  int reads = 0;

  @override
  int get length => _length;

  @override
  set length(int value) => throw UnsupportedError('immutable');

  @override
  Object? operator [](int index) {
    reads++;
    throw StateError('element must not be read');
  }

  @override
  void operator []=(int index, Object? value) => throw UnsupportedError('immutable');
}

final class _SingleReadIterable<T> extends IterableBase<T> {
  _SingleReadIterable(this.value);
  final T value;
  int moves = 0;

  @override
  Iterator<T> get iterator => _SingleReadIterator(this);
}

final class _SingleReadIterator<T> implements Iterator<T> {
  _SingleReadIterator(this.owner);
  final _SingleReadIterable<T> owner;

  @override
  T get current => owner.value;

  @override
  bool moveNext() {
    if (++owner.moves > 1) throw StateError('iterable was eagerly consumed');
    return true;
  }
}

void main() {
  test('generated concrete field bridges expose inherited identities and defaults', () {
    final interpreter = D4rt();
    registerD4rtSdkInspection(interpreter);
    final result = interpreter.execute(
      source: '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
Map<String, Object?> main() {
  final locale = LocaleTag.tryParse('en')!;
  final label = LocalizedText({locale: 'Shared label'});
  final option = ChoiceOption(id: 'o', label: label);
  final fields = <SearchField>[
    TextField(id: 'text', label: label, defaultValue: TextValue('v')),
    NumberField(id: 'number', label: label, defaultValue: NumberValue(3)),
    BooleanField(id: 'boolean', label: label, defaultValue: BooleanValue(false)),
    SingleChoiceField(id: 'single', label: label, options: [option], defaultValue: SingleChoiceValue('o')),
    MultiChoiceField(id: 'multi', label: label, options: [option],
      defaultPositiveMode: PositiveMatchMode.any, defaultValue: MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['o'])),
    RangeField(id: 'range', label: label, defaultValue: RangeValue(min: 1)),
  ];
  final section = SearchSection(id: 'section', label: label, kind: SearchSectionKind.advanced, fields: fields);
  return {'ids': [for (final f in fields) f.id],
    'labels': [for (final f in fields) f.label.resolve(locale)],
    'defaults': [for (final f in fields) f.defaultValue != null],
    'kind': section.kind.id};
}
''',
    );
    expect(result, {
      'ids': ['text', 'number', 'boolean', 'single', 'multi', 'range'],
      'labels': List.filled(6, 'Shared label'),
      'defaults': List.filled(6, true),
      'kind': 'advanced',
    });
  });

  test('localized iterable accepts map entries without eager consumption', () {
    final interpreter = D4rt();
    registerD4rtSdkInspection(interpreter);
    const source = '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
bool main(dynamic values) => LocalizedText.hasValues(values);
''';
    final typed = _SingleReadIterable<MapEntry<Object?, Object?>>(const MapEntry('en', 'Hello'));
    expect(interpreter.execute(source: source, positionalArgs: [typed]), isTrue);
    expect(typed.moves, 1);
    final dynamicElements = _SingleReadIterable<Object?>(const MapEntry('en', 'Hello'));
    expect(interpreter.execute(source: source, positionalArgs: [dynamicElements]), isTrue);
    expect(dynamicElements.moves, 1);
    expect(
      interpreter.execute(
        source: '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
List<bool> main() => [
  LocalizedText.hasValues({'en': 'Hello'}.entries),
  LocalizedText.hasValues(<String, String>{}.entries),
];
''',
      ),
      [true, false],
    );
  });

  test('oversized storage batch is rejected before bridge reads elements', () async {
    final context = createNativeSourceContext((operation, payload) {
      if (operation == 'runtime.info') {
        return {'platform': 'windows', 'locale': 'en', 'capabilities': <String>[]};
      }
      throw StateError('unexpected host dispatch');
    });
    final interpreter = D4rt();
    registerD4rtNativeSdk(interpreter, context);
    final operations = _UnreadableList(65);
    final result = await interpreter.execute(
      source: '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
Future<String> main(dynamic operations) async {
  try { await SourceProvider().context.storage.batch(operations); }
  on SourceStorageException catch (error) { return error.code; }
  return 'accepted';
}
''',
      positionalArgs: [operations],
    );
    expect(result, 'storage.invalid_value');
    expect(operations.reads, 0);
  });

  test('capability admission preserves storage errors and dropped-log reporting', () async {
    final logs = <Object?>[];
    var storageCalls = 0;
    final context = createNativeSourceContext((operation, payload) {
      if (operation == 'runtime.info') {
        return {'platform': 'windows', 'locale': 'en', 'capabilities': <String>[]};
      }
      if (operation == 'logger.write') {
        logs.add(payload);
        return null;
      }
      storageCalls++;
      return {'value': null};
    });
    final interpreter = D4rt();
    registerD4rtNativeSdk(interpreter, context);
    final result = await interpreter.execute(
      source: '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
final class SourceProvider extends SourceProviderBase {
  Future<SourceSearchSchema> getSearchSchema() async => SourceSearchSchema();
  Future<SourceSearchResult> search(SourceSearchRequest request) async => SourceSearchResult(items: []);
  Future<SourceTitleDetails> getTitle(SourceTitleId id) async => throw const SourceNotFoundException();
}
Future<Map<String, Object?>> main() async {
  final context = SourceProvider().context;
  var valueCode = '';
  var keyCode = '';
  var batchCode = '';
  var batchKey = '';
  var batchValue = '';
  var wrongType = false;
  var wrongMessageWithLargeDetails = false;
  var wrongDetailsWithLargeMessage = false;
  var wrongMapKey = false;
  try { await context.storage.set('key', List.filled(1001, 0)); }
  on SourceStorageException catch (error) { valueCode = error.code; }
  try { await context.storage.get('k' * 65537); }
  on SourceStorageException catch (error) { keyCode = error.code; }
  try { await context.storage.batch(List.filled(65, StorageOperation.remove('key'))); }
  on SourceStorageException catch (error) { batchCode = error.code; }
  try { await context.storage.batch([StorageOperation.remove('k' * 65537)]); }
  on SourceStorageException catch (error) { batchKey = error.code; }
  try { await context.storage.batch([StorageOperation.set('key', List.filled(1001, 0))]); }
  on SourceStorageException catch (error) { batchValue = error.code; }
  context.logger.info('x' * 65537);
  context.logger.info('bounded', {'k': 'x' * 65537});
  try { context.logger.info(7 as dynamic); } on ArgumentError { wrongType = true; }
  try { context.logger.info(7 as dynamic, {'k': 'x' * 65537}); }
  on ArgumentError { wrongMessageWithLargeDetails = true; }
  try { context.logger.info('x' * 65537, 7 as dynamic); }
  on ArgumentError { wrongDetailsWithLargeMessage = true; }
  try { context.logger.info('bounded', {7: 'bad'} as dynamic); }
  on ArgumentError { wrongMapKey = true; }
  context.logger.info('normal', {'ok': true});
  return {'value': valueCode, 'key': keyCode, 'batch': batchCode, 'wrongType': wrongType,
    'batchKey': batchKey, 'batchValue': batchValue,
    'wrongMessageWithLargeDetails': wrongMessageWithLargeDetails,
    'wrongDetailsWithLargeMessage': wrongDetailsWithLargeMessage, 'wrongMapKey': wrongMapKey};
}
''',
    );
    expect(result, {
      'value': 'storage.invalid_value',
      'key': 'storage.invalid_key',
      'batch': 'storage.invalid_value',
      'batchKey': 'storage.invalid_key',
      'batchValue': 'storage.invalid_value',
      'wrongType': true,
      'wrongMessageWithLargeDetails': true,
      'wrongDetailsWithLargeMessage': true,
      'wrongMapKey': true,
    });
    expect(storageCalls, 0);
    expect(logs, [
      null,
      null,
      {
        'level': 'info',
        'message': 'normal',
        'details': {'ok': true},
      },
    ]);
  });

  test('generated SDK bridges execute every search field and selection variant', () {
    final interpreter = D4rt();
    registerD4rtSdkInspection(interpreter);
    final result = interpreter.execute(
      source: '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
Map<String, Object?> main() {
  final label = LocalizedText({LocaleTag.tryParse('en')!: 'Label'});
  final option = ChoiceOption(id: 'o', label: label);
  final text = TextField(id: 't', label: label);
  final number = NumberField(id: 'n', label: label, min: 0, max: 10);
  final flag = BooleanField(id: 'b', label: label);
  final single = SingleChoiceField(id: 's', label: label, options: [option]);
  final multi = MultiChoiceField(id: 'm', label: label, options: [option],
    defaultPositiveMode: PositiveMatchMode.any);
  final range = RangeField(id: 'r', label: label, min: 0, max: 10);
  final schema = SourceSearchSchema(
    sections: [SearchSection(id: 'section', label: label,
      kind: SearchSectionKind.basic, fields: [text, number, flag, single, multi, range])],
    sorts: [SortDefinition(id: 'sort', label: label, directions: [SourceSortDirection.ascending])]);
  final request = SourceSearchRequest(values: {
    't': TextValue('hello'), 'n': NumberValue(3), 'b': BooleanValue(false),
    's': SingleChoiceValue('o'), 'm': MultiChoiceValue(positiveMode: PositiveMatchMode.any, included: ['o']),
    'r': RangeValue(min: 2, max: 5),
  }, sort: SourceSortSelection(id: 'sort', direction: SourceSortDirection.ascending));
  SearchSchemaValidator.validateRequest(schema, request);
  return {'text': text.read(request)!.value, 'number': number.read(request)!.value,
    'flag': flag.read(request)!.value, 'single': single.read(request)!.optionId,
    'multi': multi.read(request)!.included.single, 'range': range.read(request)!.max,
    'fields': schema.sections.single.fields.length};
}
''',
    );
    expect(result, {
      'text': 'hello',
      'number': 3,
      'flag': false,
      'single': 'o',
      'multi': 'o',
      'range': 5,
      'fields': 6,
    });
  });

  test('production SDK registration rejects oversized arguments before reading elements', () {
    final interpreter = D4rt();
    registerD4rtSdkInspection(interpreter);
    final fields = _UnreadableList();
    final result = interpreter.execute(
      source: '''
import 'package:shinga_plugin_sdk/shinga_plugin_sdk.dart';
String main(dynamic fields) {
  try { SourceHttpBody.form(fields); }
  on SourceHttpException catch (error) { return error.code; }
  return 'accepted';
}
''',
      positionalArgs: [fields],
    );
    expect(result, 'http.invalid_request');
    expect(fields.reads, 0);
  });
}
