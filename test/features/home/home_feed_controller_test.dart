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
SourceSuccess<CatalogHome> _success(SourceReference source, List<CatalogTitlePreview> items) =>
    SourceSuccess(
      CatalogHome([
        CatalogHomeSection(
          id: 'main',
          title: _text('Main'),
          kind: CatalogHomeKind.popular,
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
}
