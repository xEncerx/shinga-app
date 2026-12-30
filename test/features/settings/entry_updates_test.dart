import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_host_network/plugin_host_network.dart';
import 'package:shinga/core/storage/app_database.dart';
import 'package:shinga/features/settings/data/repositories/app_settings_repository_impl.dart';
import 'package:shinga/features/settings/domain/domain.dart';
import 'package:shinga/features/settings/domain/models/filter_edit.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';

void main() {
  test('renaming into a later header rejects the entire write and keeps retry possible', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final repository = AppSettingsRepositoryImpl(db.appSettingsDao);
    final owner = PluginHeadersCubit(
      repository,
      PluginNetworkService.validateUserHeaders,
      PluginNetworkService.defaultHeaders,
    );
    addTearDown(db.close);
    addTearDown(owner.close);
    for (final (entry, problem) in [
      (const MapEntry('AcCePt', 'text/html'), HeaderProblem.duplicate),
      (const MapEntry('authorization', 'invalid'), HeaderProblem.name),
      (const MapEntry('custom', 'a\rb'), HeaderProblem.value),
      (MapEntry('custom', 'a' * 65520), HeaderProblem.budget),
    ]) {
      expect(await owner.save(entry, original: 'user-agent'), isFalse);
      expect(owner.state, PluginHeaders$Invalid(problem));
      expect((await repository.watchSettings().first).pluginHeaders, isNull);
    }
    expect(await owner.save(const MapEntry('X-Test', 'ok'), original: 'user-agent'), isTrue);
    final headers = (await repository.watchSettings().first).pluginHeaders!;
    expect(headers, {'x-test': 'ok', 'accept': '*/*', 'accept-encoding': 'gzip'});
    for (final name in headers.keys) {
      await owner.delete(name);
    }
    final empty = (await repository.watchSettings().first).pluginHeaders;
    expect(empty, isEmpty);
    expect(owner.canRestore(empty), isTrue);
    await owner.restore();
    expect((await repository.watchSettings().first).pluginHeaders, isNull);
    expect(owner.canRestore({...PluginNetworkService.defaultHeaders}), isFalse);
  });

  test('filter editing excludes only the edited entry and preserves order', () {
    const first = AdBlockerFilterSubscription(url: 'https://example.org/a');
    const edit = FilterEdit([
      first,
      AdBlockerFilterSubscription(url: 'https://example.org/b'),
    ], position: 1);
    expect(edit.validate('https://EXAMPLE.org:443/a#list'), FilterProblem.duplicate);
    expect(edit.validate('https://example.org/b'), isNull);
    expect(parseFilterAddress('https://example.org/%FF'), isNull);
    expect(parseFilterAddress('https://example.org/%D1%8F')?.pathSegments.last, 'я');
    for (final invalid in [
      'file:///tmp/a',
      'http://',
      'https://bad host/a',
      'https://example.org:90000',
      'https://example.org/%FF',
      'https://example.org/a?query=%E2%82',
    ]) {
      expect(edit.validate(invalid), FilterProblem.invalid);
    }
    expect(edit.apply(' https://example.org/c '), [
      first,
      const AdBlockerFilterSubscription(url: 'https://example.org/c'),
    ]);
    expect(edit.apply(null), [first]);
  });
}
