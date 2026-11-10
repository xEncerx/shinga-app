import 'dart:async';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:shinga/features/plugins/plugins.dart';

part 'home_feed_controller.freezed.dart';
part 'home_feed_state.dart';

/// Owns incremental aggregation and rebuild-stable random carousel selection.
final class HomeFeedCubit extends Cubit<HomeFeedState> {
  /// Watches source installation/readiness changes.
  HomeFeedCubit(this._manager, this._catalog) : super(const HomeFeedState()) {
    _installed = _manager.watchInstalled().listen((plugins) {
      final key = plugins
          .map(
            (p) =>
                '${p.reference.pluginId}:${p.reference.installationId}:${p.digest}:${p.enabled}:${p.readiness.name}',
          )
          .join('|');
      if (_key != key) {
        _key = key;
        reload();
      }
    }, onError: _onError);
  }

  final PluginManagerApi _manager;
  final SourceCatalogApi _catalog;
  final _random = Random();
  String? _key;
  StreamSubscription<List<InstalledPlugin>>? _installed;
  StreamSubscription<List<SourceLoadState<CatalogHome>>>? _load;
  int _generation = 0;
  final Set<SourceReference> _notified = {};
  final Set<SourceTitleReference> _seen = {};
  final Set<Future<void>> _cancellations = {};
  bool _closing = false;

  void _onError(Object error, StackTrace stack) {
    addError(error, stack);
    if (!_closing && !isClosed && state.carousel.isEmpty) {
      emit(HomeFeedState(status: HomeFeedStatus.failed, notice: state.notice));
    }
  }

  void _cancel(StreamSubscription<List<SourceLoadState<CatalogHome>>>? subscription) {
    if (subscription == null) return;
    final work = subscription.cancel();
    _cancellations.add(work);
    unawaited(
      work.then<void>(
        (_) => _cancellations.remove(work),
        onError: (Object error, StackTrace stack) {
          _cancellations.remove(work);
          addError(error, stack);
        },
      ),
    );
  }

  /// Retries a whole-feed failure; no general refresh control is exposed.
  void reload() {
    if (_closing || isClosed) return;
    final generation = ++_generation;
    _cancel(_load);
    _notified.clear();
    _seen.clear();
    emit(const HomeFeedState());
    _load = _catalog.watchGlobalHome().listen((states) {
      if (isClosed || generation != _generation) return;
      final groups = <CatalogHomeKind, Map<SourceTitleReference, CatalogTitlePreview>>{};
      for (final source in states) {
        if (source.result case SourceSuccess<CatalogHome>(:final value)) {
          for (final section in value.sections) {
            if (section.kind == CatalogHomeKind.custom) continue;
            final group = groups.putIfAbsent(section.kind, () => {});
            for (final item in section.items) {
              group.putIfAbsent(item.reference, () => item);
            }
          }
        }
      }
      final unique = <SourceTitleReference, CatalogTitlePreview>{
        for (final group in groups.values) ...group,
      };
      final retained = state.carousel.where((item) => unique.containsKey(item.reference)).toList();
      final incoming = unique.values.where((item) => !_seen.contains(item.reference)).toList()
        ..shuffle(_random);
      for (final item in incoming) {
        _seen.add(item.reference);
        if (retained.length < 30) {
          retained.add(item);
        } else {
          final slot = _random.nextInt(_seen.length);
          if (slot < 30) retained[slot] = item;
        }
      }
      final loading = states.any((s) => s.loading);
      final successes = states.where((s) => s.result is SourceSuccess<CatalogHome>).length;
      final failures = states.where((s) => s.result is SourceFailure<CatalogHome>);
      bool unavailable(SourceFailureReason reason) =>
          reason is SourceDisabled ||
          reason is SourceIncompatible ||
          reason is SourceConfigurationRequired;
      final unsupported =
          states.any((s) => s.result is SourceUnsupported<CatalogHome>) &&
          successes == 0 &&
          failures.every((s) => unavailable((s.result! as SourceFailure<CatalogHome>).reason));
      final status = unique.isNotEmpty
          ? HomeFeedStatus.content
          : states.isEmpty
          ? HomeFeedStatus.noSources
          : loading
          ? HomeFeedStatus.loading
          : unsupported
          ? HomeFeedStatus.unsupported
          : successes > 0
          ? HomeFeedStatus.empty
          : HomeFeedStatus.failed;
      SourceFailureReason? partial;
      if (unique.isNotEmpty) {
        for (final failed in failures) {
          final reason = (failed.result! as SourceFailure<CatalogHome>).reason;
          if (!unavailable(reason) && _notified.add(failed.source)) partial = reason;
        }
      }
      emit(
        HomeFeedState(
          status: status,
          carousel: List.unmodifiable(retained),
          groups: Map.unmodifiable({
            for (final entry in groups.entries)
              entry.key: List<CatalogTitlePreview>.unmodifiable(entry.value.values),
          }),
          partialFailure: partial,
          notice: state.notice + (partial == null ? 0 : 1),
        ),
      );
    }, onError: _onError);
  }

  @override
  Future<void> close() async {
    _closing = true;
    _generation++;
    Object? failure;
    StackTrace? failureStack;
    Future<void> finish(Future<void> Function() action) async {
      try {
        await action();
      } on Object catch (error, stack) {
        if (failure == null) {
          failure = error;
          failureStack = stack;
        } else {
          addError(error, stack);
        }
      }
    }

    await finish(() async {
      await _installed?.cancel();
    });
    await finish(() async {
      await _load?.cancel();
    });
    await finish(() async {
      await Future.wait(_cancellations.toList());
    });
    await finish(super.close);
    if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
  }
}
