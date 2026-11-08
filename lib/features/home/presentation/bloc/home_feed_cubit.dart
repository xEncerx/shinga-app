import 'dart:async';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Important whole-feed states without per-source presentation blocks.
enum HomeFeedStatus {
  /// Initial or replacement loading.
  loading,

  /// No sources are installed.
  noSources,

  /// Every usable source lacks a home.
  unsupported,

  /// Successful sources contain no titles.
  empty,

  /// No successful source could load.
  failed,

  /// At least one real title is available.
  content,
}

/// Stable random selection plus semantic combined groups.
final class HomeFeedState {
  /// Publishes an immutable feed snapshot.
  const HomeFeedState({
    this.status = HomeFeedStatus.loading,
    this.carousel = const [],
    this.groups = const {},
    this.partialFailure,
    this.notice = 0,
  });

  /// Important whole-screen condition.
  final HomeFeedStatus status;

  /// At most thirty unique source/title references.
  final List<CatalogTitlePreview> carousel;

  /// Combined semantic groups in provider item order.
  final Map<CatalogHomeKind, List<CatalogTitlePreview>> groups;

  /// Honest typed partial failure, shown once by a listener.
  final SourceFailureReason? partialFailure;

  /// Monotonic one-shot notification identity.
  final int notice;
}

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
    });
  }
  final PluginManager _manager;
  final SourceCatalog _catalog;
  final _random = Random();
  String? _key;
  StreamSubscription<List<InstalledPlugin>>? _installed;
  StreamSubscription<List<SourceLoadState<CatalogHome>>>? _load;
  int _generation = 0;
  final Set<SourceReference> _notified = {};
  final Set<SourceTitleReference> _seen = {};

  /// Retries a whole-feed failure; no general refresh control is exposed.
  void reload() {
    final generation = ++_generation;
    unawaited(_load?.cancel());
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
    });
  }

  @override
  Future<void> close() async {
    _generation++;
    await _installed?.cancel();
    await _load?.cancel();
    await super.close();
  }
}
