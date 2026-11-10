import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:plugin_runtime/plugin_runtime.dart';
import 'package:shinga/features/plugins/domain/domain.dart';

part 'source_home_controller.freezed.dart';
part 'source_home_state.dart';

/// Owns source home loading, cancellation and retained refresh content.
final class SourceHomeCubit extends Cubit<SourceHomeState> {
  /// Watches the concrete source installation.
  SourceHomeCubit(this._manager, this._catalog, {required this.source})
    : super(const SourceHomeState()) {
    _installed = _manager.watchInstalled().listen(
      (plugins) {
        final key = plugins
            .where((plugin) => plugin.reference == source)
            .map(
              (p) =>
                  '${p.reference.pluginId}:${p.reference.installationId}:${p.digest}:${p.enabled}:${p.readiness.name}',
            )
            .join('|');
        if (_key != key) {
          _key = key;
          unawaited(
            reload().catchError((Object error, StackTrace stack) {
              if (!isClosed) addError(error, stack);
            }),
          );
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!isClosed) addError(error, stack);
      },
    );
  }
  final PluginManagerApi _manager;
  final SourceCatalogApi _catalog;

  /// Concrete source execution identity.
  final SourceReference source;
  String? _key;
  StreamSubscription<List<InstalledPlugin>>? _installed;
  PluginCancellationController? _cancellation;
  final Set<Future<void>> _pending = {};
  int _generation = 0;
  bool _closing = false;

  /// Completes with the actual refresh request while retaining good content.
  Future<void> reload() {
    if (_closing || isClosed) return Future.error(StateError('Source home is closed'));
    final work = _reload();
    _pending.add(work);
    unawaited(
      work.then<void>(
        (_) {
          _pending.remove(work);
        },
        onError: (Object _, StackTrace _) {
          _pending.remove(work);
        },
      ),
    );
    return work;
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    _cancellation?.cancel();
    final cancellation = PluginCancellationController();
    _cancellation = cancellation;
    emit(SourceHomeState(home: state.home, result: state.result, notice: state.notice));
    final SourceResult<CatalogHome> result;
    try {
      result = await _catalog.getHome(source, cancellation: cancellation.token);
    } on Object catch (error, stack) {
      addError(error, stack);
      if (!_closing && !isClosed && generation == _generation) {
        final hasContent = state.home?.sections.any((section) => section.items.isNotEmpty) ?? false;
        emit(
          SourceHomeState(
            home: state.home,
            result: state.result,
            unexpectedFailure: true,
            loading: false,
            notice: state.notice + (hasContent ? 1 : 0),
          ),
        );
      }
      return;
    }
    if (!_closing && !isClosed && generation == _generation) {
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
    _closing = true;
    _generation++;
    _cancellation?.cancel();
    Object? failure;
    StackTrace? failureStack;
    try {
      await _installed?.cancel();
    } on Object catch (error, stack) {
      failure = error;
      failureStack = stack;
    }
    try {
      await Future.wait(_pending);
    } on Object catch (error, stack) {
      if (failure == null) {
        failure = error;
        failureStack = stack;
      } else {
        addError(error, stack);
      }
    } finally {
      await super.close();
    }
    if (failure != null) Error.throwWithStackTrace(failure, failureStack!);
  }
}
