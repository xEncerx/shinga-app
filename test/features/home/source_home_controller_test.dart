import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/home/presentation/state/state.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

final class _Manager implements PluginManagerApi {
  @override
  Stream<List<InstalledPlugin>> watchInstalled() => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Catalog implements SourceCatalogApi {
  final requests = <Completer<SourceResult<CatalogHome>>>[];
  final cancellations = <PluginCancellationToken?>[];

  @override
  Future<SourceResult<CatalogHome>> getHome(
    SourceReference source, {
    PluginCancellationToken? cancellation,
  }) {
    cancellations.add(cancellation);
    final request = Completer<SourceResult<CatalogHome>>();
    requests.add(request);
    return request.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Errors extends BlocObserver {
  final errors = <(Object, StackTrace)>[];
  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    errors.add((error, stackTrace));
    super.onError(bloc, error, stackTrace);
  }
}

void main() {
  test('replaced refresh cancels earlier work and ignores its late result', () async {
    final catalog = _Catalog();
    final controller = SourceHomeCubit(
      _Manager(),
      catalog,
      source: const SourceReference(pluginId: 'source', installationId: 'installation'),
    );
    final first = controller.reload();
    final second = controller.reload();
    expect(catalog.cancellations.first!.isCancelled, isTrue);

    const current = SourceFailure<CatalogHome>(SourceDisabled());
    catalog.requests[1].complete(current);
    await second;
    catalog.requests[0].complete(const SourceFailure<CatalogHome>(SourceChanged()));
    await first;
    expect(controller.state.result, same(current));
    expect(controller.state.loading, isFalse);
    await controller.close();
  });

  test('failed refresh retains the last successful sections', () async {
    const source = SourceReference(pluginId: 'source', installationId: 'installation');
    final locale = LocaleTag.tryParse('en')!;
    final text = LocalizedText({locale: 'Title'});
    final title = CatalogTitlePreview(
      reference: const SourceTitleReference(source, 'id'),
      title: text,
    );
    final home = CatalogHome([
      CatalogHomeSection(
        id: 'section',
        title: text,
        kind: CatalogHomeKind.popular,
        layout: CatalogHomeLayout.carousel,
        items: [title],
      ),
    ]);
    final catalog = _Catalog();
    final controller = SourceHomeCubit(_Manager(), catalog, source: source);
    final initial = controller.reload();
    catalog.requests.single.complete(
      SourceSuccess(
        home,
        SourceEnvironment(source: source, digest: 'digest', settingsRevision: 0, locale: locale),
      ),
    );
    await initial;
    final refresh = controller.reload();
    expect(controller.state.home, same(home));
    catalog.requests.last.complete(const SourceFailure<CatalogHome>(SourceTimedOut()));
    await refresh;
    expect(controller.state.home, same(home));
    expect(controller.state.result, isA<SourceFailure<CatalogHome>>());
    expect(controller.state.notice, 1);
    await controller.close();
  });

  test('unexpected initial failure is reported and retry clears the failure', () async {
    final previous = Bloc.observer;
    final errors = _Errors();
    Bloc.observer = errors;
    addTearDown(() => Bloc.observer = previous);
    final catalog = _Catalog();
    final controller = SourceHomeCubit(
      _Manager(),
      catalog,
      source: const SourceReference(pluginId: 'source', installationId: 'installation'),
    );
    final request = controller.reload();
    final error = StateError('unexpected');
    final stack = StackTrace.current;
    catalog.requests.single.completeError(error, stack);
    await request;
    expect(controller.state.unexpectedFailure, isTrue);
    expect(controller.state.loading, isFalse);
    expect(controller.state.home, isNull);
    expect(errors.errors.single.$1, same(error));
    expect(errors.errors.single.$2, same(stack));
    final retry = controller.reload();
    expect(controller.state.unexpectedFailure, isFalse);
    catalog.requests.last.complete(const SourceUnsupported<CatalogHome>());
    await retry;
    expect(controller.state.unexpectedFailure, isFalse);
    expect(controller.state.result, isA<SourceUnsupported<CatalogHome>>());
    await controller.close();
  });

  test('unexpected refresh reports failure while retaining last successful content', () async {
    final previous = Bloc.observer;
    final errors = _Errors();
    Bloc.observer = errors;
    addTearDown(() => Bloc.observer = previous);
    const source = SourceReference(pluginId: 'source', installationId: 'installation');
    final locale = LocaleTag.tryParse('en')!;
    final text = LocalizedText({locale: 'Title'});
    final title = CatalogTitlePreview(
      reference: const SourceTitleReference(source, 'id'),
      title: text,
    );
    final home = CatalogHome([
      CatalogHomeSection(
        id: 'section',
        title: text,
        kind: CatalogHomeKind.popular,
        layout: CatalogHomeLayout.carousel,
        items: [title],
      ),
    ]);
    final catalog = _Catalog();
    final controller = SourceHomeCubit(_Manager(), catalog, source: source);
    final initial = controller.reload();
    catalog.requests.single.complete(
      SourceSuccess(
        home,
        SourceEnvironment(source: source, digest: 'digest', settingsRevision: 0, locale: locale),
      ),
    );
    await initial;
    final refresh = controller.reload();
    final error = StateError('refresh failed');
    final stack = StackTrace.current;
    catalog.requests.last.completeError(error, stack);
    await refresh;
    expect(controller.state.home, same(home));
    expect(controller.state.unexpectedFailure, isTrue);
    expect(controller.state.notice, 1);
    expect(errors.errors.single.$1, same(error));
    expect(errors.errors.single.$2, same(stack));
    await controller.close();
  });
}
