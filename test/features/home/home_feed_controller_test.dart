import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/home/presentation/state/state.dart';
import 'package:shinga/features/plugins/plugins.dart';

const _a = SourceReference(pluginId: 'a', installationId: 'one');
const _b = SourceReference(pluginId: 'b', installationId: 'two');
final LocaleTag _locale = LocaleTag.tryParse('en')!;
LocalizedText _text(String value) => LocalizedText({_locale: value});
CatalogTitlePreview _title(SourceReference source, String id) => CatalogTitlePreview(
  reference: SourceTitleReference(source, id),
  title: _text(id),
);
SourceSuccess<CatalogHome> _success(
  SourceReference source,
  List<CatalogTitlePreview> items, {
  List<CatalogHomeKind> kinds = const [CatalogHomeKind.popular],
}) => SourceSuccess(
  CatalogHome([
    for (final kind in kinds)
      CatalogHomeSection(
        id: kind.name,
        title: _text(kind.name),
        kind: kind,
        layout: CatalogHomeLayout.carousel,
        items: items,
      ),
  ]),
  SourceEnvironment(source: source, digest: 'digest', settingsRevision: 0, locale: _locale),
);

final class _Manager implements PluginManagerApi {
  @override
  Stream<List<InstalledPlugin>> watchInstalled() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Catalog implements SourceCatalogApi {
  final updates = StreamController<List<SourceLoadState<CatalogHome>>>.broadcast(sync: true);
  @override
  Stream<List<SourceLoadState<CatalogHome>>> watchGlobalHome() => updates.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('partial home content remains visible and selected items remain stable', () async {
    final catalog = _Catalog();
    final controller = HomeFeedCubit(_Manager(), catalog)..reload();
    final first = _title(_a, 'first');
    catalog.updates.add([
      SourceLoadState(source: _a, loading: false, result: _success(_a, [first])),
      const SourceLoadState<CatalogHome>(source: _b, loading: true),
    ]);
    expect(controller.state.status, HomeFeedStatus.content);
    expect(controller.state.carousel.single.reference, first.reference);
    final second = _title(_b, 'second');
    catalog.updates.add([
      SourceLoadState(source: _a, loading: false, result: _success(_a, [first])),
      SourceLoadState(source: _b, loading: false, result: _success(_b, [second])),
    ]);
    expect(controller.state.carousel.map((item) => item.reference), [
      first.reference,
      second.reference,
    ]);
    expect(controller.state.groups[CatalogHomeKind.popular]!.length, 2);
    await controller.close();
    expect(catalog.updates.isClosed, isFalse);
    await catalog.updates.close();
  });

  test('streamed groups lend pending quotas and reclaim them without reshuffling pools', () async {
    const c = SourceReference(pluginId: 'c', installationId: 'three');
    final catalog = _Catalog();
    final controller = HomeFeedCubit(_Manager(), catalog)..reload();
    addTearDown(() async {
      await controller.close();
      await catalog.updates.close();
    });
    final results = {
      for (final source in [_a, _b, c])
        source: _success(
          source,
          List.generate(45, (index) => _title(source, 'title-$index')),
          kinds: [CatalogHomeKind.latest, CatalogHomeKind.popular],
        ),
    };
    final loaded = <SourceReference>{};
    void emit() => catalog.updates.add([
      for (final source in [_a, _b, c])
        SourceLoadState(
          source: source,
          loading: !loaded.contains(source),
          result: loaded.contains(source) ? results[source] : null,
        ),
    ]);
    emit();
    loaded.add(_a);
    emit();
    final first = controller.state.groups;
    for (final items in first.values) {
      expect(items, hasLength(30));
      expect(items.map((item) => item.reference).toSet(), hasLength(30));
    }
    loaded.add(_b);
    emit();
    for (final entry in controller.state.groups.entries) {
      for (final source in [_a, _b]) {
        expect(entry.value.where((item) => item.reference.source == source), hasLength(15));
      }
      final aReferences = entry.value
          .where((item) => item.reference.source == _a)
          .map((item) => item.reference);
      expect(aReferences, first[entry.key]!.take(15).map((item) => item.reference));
    }
    loaded.add(c);
    emit();
    for (final items in controller.state.groups.values) {
      expect(items, hasLength(30));
      for (final source in [_a, _b, c]) {
        expect(items.where((item) => item.reference.source == source), hasLength(10));
      }
    }
    final balanced = controller.state.groups;
    emit();
    expect(controller.state.groups, balanced);
    expect(controller.state.carousel, hasLength(30));
  });

  test('failed, unsupported, empty and small groups return unused slots', () async {
    final catalog = _Catalog();
    final controller = HomeFeedCubit(_Manager(), catalog)..reload();
    addTearDown(() async {
      await controller.close();
      await catalog.updates.close();
    });
    final many = List.generate(40, (index) => _title(_a, 'title-$index'));
    final few = List.generate(3, (index) => _title(_b, 'title-$index'));
    void emit(SourceResult<CatalogHome> result) => catalog.updates.add([
      SourceLoadState(source: _a, loading: false, result: _success(_a, [...many, ...many])),
      SourceLoadState(source: _b, loading: false, result: result),
    ]);
    emit(_success(_b, few));
    final items = controller.state.groups[CatalogHomeKind.popular]!;
    expect(items, hasLength(30));
    expect(items.where((item) => item.reference.source == _a), hasLength(27));
    expect(items.where((item) => item.reference.source == _b), hasLength(3));
    expect(items.map((item) => item.reference).toSet(), hasLength(30));
    for (final result in <SourceResult<CatalogHome>>[
      const SourceFailure(SourceTimedOut()),
      const SourceUnsupported(),
      _success(_b, []),
    ]) {
      emit(result);
      final fallback = controller.state.groups[CatalogHomeKind.popular]!;
      expect(fallback, hasLength(30));
      expect(fallback.every((item) => item.reference.source == _a), isTrue);
    }
    controller.reload();
    emit(_success(_b, few, kinds: [CatalogHomeKind.latest]));
    expect(controller.state.groups[CatalogHomeKind.popular], hasLength(30));
    expect(controller.state.groups[CatalogHomeKind.latest], unorderedEquals(few));
  });

  test('remainder gives no source a second slot before other available sources', () async {
    final catalog = _Catalog();
    final controller = HomeFeedCubit(_Manager(), catalog)..reload();
    addTearDown(() async {
      await controller.close();
      await catalog.updates.close();
    });
    catalog.updates.add([
      for (var index = 0; index < 31; index++)
        SourceLoadState(
          source: SourceReference(pluginId: 'source-$index', installationId: 'one'),
          loading: false,
          result: _success(
            SourceReference(pluginId: 'source-$index', installationId: 'one'),
            List.generate(
              2,
              (title) => _title(
                SourceReference(pluginId: 'source-$index', installationId: 'one'),
                'title-$title',
              ),
            ),
          ),
        ),
    ]);
    final items = controller.state.groups[CatalogHomeKind.popular]!;
    expect(items, hasLength(30));
    expect(items.map((item) => item.reference.source).toSet(), hasLength(30));
  });
}
