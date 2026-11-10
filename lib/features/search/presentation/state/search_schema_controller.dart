import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:shinga/features/plugins/plugins.dart';

part 'search_schema_controller.freezed.dart';
part 'search_schema_state.dart';

/// Owns the filter surface's schema request and retries.
final class SearchSchemaController extends Cubit<SearchSchemaState> {
  /// Borrows the page's schema operation.
  SearchSchemaController(this._load) : super(const SearchSchemaState());

  final Future<SourceResult<CatalogSearchSchema>> Function() _load;
  Future<void>? _pending;
  bool _closing = false;

  /// Starts or retries loading when no request is pending.
  void reload() {
    if (_closing || _pending != null) return;
    emit(const SearchSchemaState());
    final work = _request();
    _pending = work;
    unawaited(work.whenComplete(() => _pending = null));
  }

  Future<void> _request() async {
    try {
      final result = await _load();
      if (!_closing) emit(SearchSchemaState(loading: false, result: result));
    } on Object catch (error, stack) {
      addError(error, stack);
      if (!_closing) emit(const SearchSchemaState(loading: false, unexpected: true));
    }
  }

  @override
  Future<void> close() async {
    _closing = true;
    await _pending;
    await super.close();
  }
}
