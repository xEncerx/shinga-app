import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/plugins.dart';

/// Keeps last good sections while refresh is running or fails.
final class SourceHomeState {
  /// Captures the latest operation separately from retained content.
  const SourceHomeState({this.home, this.result, this.loading = true, this.notice = 0});

  /// Last successfully loaded source sections.
  final CatalogHome? home;

  /// Last settled operation outcome.
  final SourceResult<CatalogHome>? result;

  /// Whether the refresh future is pending.
  final bool loading;

  /// One-shot partial-refresh failure notification.
  final int notice;
}

/// Owns source home loading, cancellation and retained refresh content.
final class SourceHomeCubit extends Cubit<SourceHomeState> {
  /// Watches the concrete source installation.
  SourceHomeCubit(this._manager, this._catalog, {required this.source})
    : super(const SourceHomeState()) {
    _installed = _manager.watchInstalled().listen((plugins) {
      final key = plugins
          .where((plugin) => plugin.reference == source)
          .map(
            (p) =>
                '${p.reference.pluginId}:${p.reference.installationId}:${p.digest}:${p.enabled}:${p.readiness.name}',
          )
          .join('|');
      if (_key != key) {
        _key = key;
        unawaited(reload());
      }
    });
  }
  final PluginManager _manager;
  final SourceCatalog _catalog;

  /// Concrete source execution identity.
  final SourceReference source;
  String? _key;
  StreamSubscription<List<InstalledPlugin>>? _installed;
  PluginCancellationController? _cancellation;
  int _generation = 0;

  /// Completes with the actual refresh request while retaining good content.
  Future<void> reload() async {
    final generation = ++_generation;
    _cancellation?.cancel();
    final cancellation = PluginCancellationController();
    _cancellation = cancellation;
    emit(SourceHomeState(home: state.home, result: state.result, notice: state.notice));
    final result = await _catalog.getHome(source, cancellation: cancellation.token);
    if (!isClosed && generation == _generation) {
      emit(
        SourceHomeState(
          home: result is SourceSuccess<CatalogHome> ? result.value : state.home,
          result: result,
          loading: false,
          notice:
              state.notice +
              ((state.home?.sections.any((section) => section.items.isNotEmpty) ?? false) &&
                      result is SourceFailure<CatalogHome>
                  ? 1
                  : 0),
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    _generation++;
    _cancellation?.cancel();
    await _installed?.cancel();
    await super.close();
  }
}
