part of 'plugin_application.dart';

/// Typed source-domain facade over the one production execution composition.
final class SourceCatalog implements SourceCatalogApi {
  SourceCatalog._(this._app);

  final PluginApplication _app;
  final Map<SourceEnvironment, _Schema> _schemas = {};
  final Set<SourceSearchSession> _sessions = {};
  final Set<PluginCancellationController> _homeLoads = {};
  final Set<Future<void>> _homeWork = {};
  bool _closed = false;

  /// Loads source-local home with its section order/layout and optional outcome.
  @override
  Future<SourceResult<CatalogHome>> getHome(
    SourceReference source, {
    PluginCancellationToken? cancellation,
  }) => _call(
    source,
    PluginSourceMethod.home,
    null,
    (value) => _SourceProfileAdapter.home(source, value),
    cancellation: cancellation,
  );

  /// Reuses declarations for the same installation, artifact, settings and locale.
  @override
  Future<SourceResult<CatalogSearchSchema>> getSearchSchema(
    SourceReference source, {
    PluginCancellationToken? cancellation,
  }) async {
    final result = await _schema(source, cancellation);
    return switch (result) {
      SourceSuccess<_Schema>(:final value, :final environment) => SourceSuccess(
        value.domain,
        environment,
      ),
      SourceFailure<_Schema>(:final reason) => SourceFailure(reason),
      SourceUnsupported<_Schema>() => const SourceUnsupported(),
    };
  }

  /// Resolves complete source-owned details without touching the legacy backend.
  @override
  Future<SourceResult<CatalogTitleDetails>> getTitle(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  }) => _call(
    title.source,
    PluginSourceMethod.title,
    title.titleId,
    (value) => _SourceProfileAdapter.title(title.source, value),
    cancellation: cancellation,
  );

  /// Resolves the optional initial reader URL through the current installation.
  @override
  Future<SourceResult<Uri>> getInitialReadUrl(
    SourceTitleReference title, {
    PluginCancellationToken? cancellation,
  }) {
    if (_closed || _app._closed) return Future.value(const SourceFailure(SourceClosed()));
    final entry = _app._manager._installed[title.source.pluginId];
    if (entry == null) return Future.value(const SourceFailure(SourceMissing()));
    return _call(
      entry.descriptor.reference,
      PluginSourceMethod.initialReadUrl,
      title.titleId,
      _SourceProfileAdapter.initialReadUrl,
      cancellation: cancellation,
    );
  }

  /// Loads each enabled ready source once per subscription and emits partial state.
  ///
  /// Unavailable reasons remain visible. Custom sections are filtered only here,
  /// never from source-local home; cancelling the subscription cancels work.
  @override
  Stream<List<SourceLoadState<CatalogHome>>> watchGlobalHome() => Stream.multi((events) {
    if (_closed || _app._closed) {
      events.closeSync();
      return;
    }
    final cancellation = PluginCancellationController();
    _homeLoads.add(cancellation);
    final sources = _app.manager.installed;
    final states = <SourceReference, SourceLoadState<CatalogHome>>{};
    for (final source in sources) {
      final unavailable = _unavailable(source);
      states[source.reference] = SourceLoadState(
        source: source.reference,
        loading: unavailable == null,
        result: unavailable == null ? null : SourceFailure(unavailable),
      );
    }
    var cancelled = false;
    void emit() {
      if (!cancelled) events.addSync(List.unmodifiable(states.values));
    }

    emit();
    final work = Future.wait(
      sources.where((source) => _unavailable(source) == null).map((source) async {
        final result = await getHome(source.reference, cancellation: cancellation.token);
        final filtered = switch (result) {
          SourceSuccess<CatalogHome>(:final value, :final environment) => SourceSuccess(
            CatalogHome(
              value.sections.where((section) => section.kind != CatalogHomeKind.custom).toList(),
            ),
            environment,
          ),
          _ => result,
        };
        states[source.reference] = SourceLoadState(
          source: source.reference,
          loading: false,
          result: filtered,
        );
        emit();
      }),
    ).then<void>((_) {});
    _homeWork.add(work);
    unawaited(
      work.then(
        (_) {
          _homeWork.remove(work);
          _homeLoads.remove(cancellation);
          if (!cancelled) events.closeSync();
        },
        onError: (Object error, StackTrace stack) {
          _homeWork.remove(work);
          _homeLoads.remove(cancellation);
          if (!cancelled) {
            events
              ..addErrorSync(error, stack)
              ..closeSync();
          }
        },
      ),
    );
    events.onCancel = () async {
      cancelled = true;
      cancellation.cancel();
      await work;
    };
  });

  /// Opens a fixed query-only global flow; no local fields, sorts or defaults apply.
  ///
  /// Throws [SearchInputInvalid] before opening a flow for invalid caller input.
  @override
  SourceSearchSession openGlobalSearch(String query) {
    _requireOpen();
    final input = CatalogSearchInput(query: query);
    _SourceProfileAdapter.requireInput(input);
    return _open(
      _app.manager.installed.map((entry) => entry.reference).toList(),
      input,
      local: false,
    );
  }

  /// Opens one fixed typed local flow; changing any inputs requires a new session.
  ///
  /// Throws [SearchInputInvalid] before acquiring a source schema for invalid input.
  @override
  SourceSearchSession openLocalSearch(SourceReference source, CatalogSearchInput input) {
    _requireOpen();
    _SourceProfileAdapter.requireInput(input);
    return _open([source], input, local: true);
  }

  /// Creates a caller-owned query boundary that closes the previous flow on replace.
  @override
  SourceSearchController createSearchController() {
    _requireOpen();
    return SourceSearchController._(this);
  }

  SourceSearchSession _open(
    List<SourceReference> sources,
    CatalogSearchInput input, {
    required bool local,
  }) {
    final session = SourceSearchSession._(this, sources, input, local);
    _sessions.add(session);
    session._start();
    return session;
  }

  SourceFailureReason? _unavailable(InstalledPlugin entry) => switch (entry.readiness) {
    PluginReadiness.ready => null,
    PluginReadiness.disabled => const SourceDisabled(),
    PluginReadiness.configurationRequired => const SourceConfigurationRequired(),
    PluginReadiness.incompatible => const SourceIncompatible(),
  };
  void _requireOpen() {
    if (_closed || _app._closed) throw const SourceClosed();
  }

  Future<SourceResult<T>> _call<T>(
    SourceReference source,
    PluginSourceMethod method,
    Object? params,
    T Function(Object?) decode, {
    PluginCancellationToken? cancellation,
    SourceFailureReason? Function(PluginHostSnapshot)? validate,
  }) async {
    if (_closed || _app._closed) return const SourceFailure(SourceClosed());
    final entry = _app._manager._installed[source.pluginId];
    if (entry == null || entry.record.installationId != source.installationId) {
      return const SourceFailure(SourceStaleInstallation());
    }
    final unavailable = _unavailable(entry.descriptor);
    if (unavailable != null) return SourceFailure(unavailable);
    SourceEnvironment? environment;
    SourceFailureReason? validationFailure;
    final Object? nativeParams;
    try {
      nativeParams = switch (method) {
        PluginSourceMethod.title ||
        PluginSourceMethod.initialReadUrl => sdk.SourceTitleId(params! as String),
        _ => params,
      };
    } on Object catch (error) {
      if (error is! ArgumentError) rethrow;
      return SourceFailure(
        SourceErrorMapper.fromTransport(
          PluginError(category: PluginErrorCategory.protocolViolation, code: 'api.params_invalid'),
        )!,
      );
    }
    final result = await entry.execution!.invoke(
      _SourceProfileAdapter.methodName(method),
      nativeParams,
      cancellation: cancellation,
      validateEnvironment: (snapshot) {
        environment = SourceEnvironment(
          source: source,
          digest: entry.record.digest,
          settingsRevision: snapshot.settingsRevision,
          locale: snapshot.locale,
        );
        validationFailure = validate?.call(snapshot);
        return validationFailure == null
            ? null
            : PluginError(
                category: PluginErrorCategory.hostDenied,
                code: 'application.validation_rejected',
              );
      },
    );
    if (cancellation?.isCancelled ?? false) return const SourceFailure(SourceCancelled());
    if (validationFailure case final reason?) return SourceFailure(reason);
    if (!result.isSuccess) {
      final reason = SourceErrorMapper.fromTransport(result.error!);
      if (reason == null) {
        return const SourceUnsupported();
      } else {
        return SourceFailure(reason);
      }
    }
    try {
      return SourceSuccess(decode(result.result), environment!);
    } on Object {
      return const SourceFailure(SourceInvalidResult());
    }
  }

  Future<SourceResult<_Schema>> _schema(
    SourceReference source,
    PluginCancellationToken? cancellation,
  ) async {
    if (_closed || _app._closed) return const SourceFailure(SourceClosed());
    if (cancellation?.isCancelled ?? false) return const SourceFailure(SourceCancelled());
    final entry = _app._manager._installed[source.pluginId];
    if (entry == null || entry.record.installationId != source.installationId) {
      return const SourceFailure(SourceStaleInstallation());
    }
    final unavailable = _unavailable(entry.descriptor);
    if (unavailable != null) return SourceFailure(unavailable);
    if (entry.settingsRevision case final revision?) {
      final environment = SourceEnvironment(
        source: source,
        digest: entry.record.digest,
        settingsRevision: revision,
        locale: _app._locale(),
      );
      if (_schemas[environment] case final cached?) {
        return SourceSuccess(cached, environment);
      }
    }
    final result = await _call(
      source,
      PluginSourceMethod.searchSchema,
      null,
      _SourceProfileAdapter.schema,
      cancellation: cancellation,
    );
    if (result case SourceSuccess<_Schema>(:final value, :final environment)) {
      _schemas.remove(environment);
      _schemas[environment] = value;
      while (_schemas.length > 64) {
        _schemas.remove(_schemas.keys.first);
      }
    }
    return result;
  }

  Future<SourceResult<_SearchPage>> _search(
    SourceReference source,
    CatalogSearchInput input,
    Object? continuation,
    bool local,
    PluginCancellationToken cancellation,
  ) async {
    Object? params;
    try {
      params = _SourceProfileAdapter.request(input, continuation);
    } on Object {
      return const SourceFailure(SearchInputInvalid());
    }
    while (!cancellation.isCancelled && !_closed && !_app._closed) {
      var schemaRequired = false;
      final result = await _call(
        source,
        PluginSourceMethod.search,
        params,
        (value) => _SourceProfileAdapter.page(source, value),
        cancellation: cancellation,
        validate: !local
            ? null
            : (snapshot) {
                final entry = _app._manager._installed[source.pluginId];
                final environment = SourceEnvironment(
                  source: source,
                  digest: entry!.record.digest,
                  settingsRevision: snapshot.settingsRevision,
                  locale: snapshot.locale,
                );
                final schema = _schemas[environment];
                if (schema == null) {
                  schemaRequired = true;
                  return const SearchSchemaUnsupported();
                }
                final invalid = _SourceProfileAdapter.validate(schema, input, continuation);
                return invalid == null ? null : SearchSelectionRejected(invalid);
              },
      );
      if (!schemaRequired ||
          result is! SourceFailure<_SearchPage> ||
          result.reason is SourceCancelled) {
        return result;
      }
      // The rejected unspawned call has already released its physical lease.
      // Fetch a schema separately, then validate again at actual search admission.
      // No recursive invocation can occupy all scheduler permits waiting on itself.
      final schema = await _schema(source, cancellation);
      if (schema case SourceFailure<_Schema>(:final reason)) return SourceFailure(reason);
      if (schema is SourceUnsupported<_Schema>) {
        return const SourceFailure(SearchSchemaUnsupported());
      }
    }
    return const SourceFailure(SourceCancelled());
  }

  void _invalidate(String pluginId) {
    _schemas.removeWhere((key, _) => key.source.pluginId == pluginId);
    for (final session in _sessions.toList()) {
      session._retireSource(pluginId);
    }
  }

  Future<void> _dispose() async {
    _closed = true;
    for (final scope in _homeLoads.toList()) {
      scope.cancel();
    }
    try {
      await Future.wait([
        ..._sessions.toList().map((session) => session.close()),
        ..._homeWork,
      ]);
    } finally {
      _schemas.clear();
    }
  }
}

/// Owns continuations, cancellation and at-most-one pagination call per source.
final class SourceSearchSession implements SourceSearchFlow {
  SourceSearchSession._(this._catalog, List<SourceReference> sources, this.input, this._local)
    : _flows = {for (final source in sources) source: _SearchFlow(source)};

  final SourceCatalog _catalog;
  final bool _local;
  final Map<SourceReference, _SearchFlow> _flows;
  final _changes = StreamController<List<SourceSearchState>>.broadcast(sync: true);
  bool _closed = false;
  Future<void>? _closure;

  /// Immutable query/selections/sort fixed for the lifetime of this flow.
  @override
  final CatalogSearchInput input;

  /// Current per-source states, including unavailable reasons.
  @override
  List<SourceSearchState> get states => List.unmodifiable(_flows.values.map((flow) => flow.state));

  /// Emits the current flow snapshot and incremental source page transitions.
  @override
  Stream<List<SourceSearchState>> watch() => Stream.multi((events) {
    final subscription = _changes.stream.listen(
      events.addSync,
      onError: events.addErrorSync,
      onDone: events.closeSync,
    );
    events
      ..addSync(states)
      ..onCancel = subscription.cancel;
  });
  void _start() {
    for (final source in _flows.keys) {
      unawaited(
        loadMore(source).catchError((Object error, StackTrace stack) {
          if (!_closed) _changes.addError(error, stack);
        }),
      );
    }
  }

  void _emit() {
    if (!_closed) _changes.add(states);
  }

  void _retireSource(String pluginId) {
    if (_closed) return;
    var changed = false;
    for (final flow in _flows.values.where((flow) => flow.source.pluginId == pluginId)) {
      changed = true;
      flow.retired = true;
      flow.cancellation.cancel();
      flow
        ..continuation = null
        ..hasMore = false
        ..failure = const SourceFailure(SourceChanged());
    }
    if (changed) _emit();
  }

  /// Requests at most one next page for the named source; siblings are untouched.
  @override
  Future<void> loadMore(SourceReference source) {
    if (_closed) return Future.error(const SourceClosed());
    final flow = _flows[source];
    if (flow == null) return Future.error(ArgumentError('Source is not in this session'));
    if (flow.retired) return Future<void>.value();
    if (flow.pending != null) return flow.pending!;
    if (!flow.hasMore) return Future<void>.value();
    final completion = Completer<void>();
    flow
      ..pending = completion.future
      ..failure = null;
    _emit();
    unawaited(() async {
      try {
        final result = await _catalog._search(
          source,
          input,
          flow.continuation,
          _local,
          flow.cancellation.token,
        );
        if (_closed || flow.retired) return;
        switch (result) {
          case SourceSuccess<_SearchPage>(:final value, :final environment):
            flow.items.addAll(value.items);
            flow
              ..continuation = value.continuation
              ..hasMore = value.continuation != null
              ..environment = environment;
          case SourceFailure<_SearchPage>(:final reason):
            flow.failure = SourceFailure(reason);
          case SourceUnsupported<_SearchPage>():
            flow.failure = const SourceFailure(SearchUnsupported());
        }
      } on Object catch (error, stack) {
        if (error is! SourceFailureReason) {
          if (_closed) {
            FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
          } else {
            _changes.addError(error, stack);
          }
        }
        if (!_closed && !flow.retired) {
          flow.failure = SourceFailure(
            error is SourceFailureReason ? error : const SourceEngineFailure(),
          );
        }
      } finally {
        flow.pending = null;
        _emit();
        if (!completion.isCompleted) completion.complete();
      }
    }());
    return completion.future;
  }

  /// Cancels queued/active calls, drains them and prevents late event delivery.
  @override
  Future<void> close() => _closure ??= _close();

  Future<void> _close() async {
    _closed = true;
    for (final flow in _flows.values) {
      flow.cancellation.cancel();
    }
    try {
      await Future.wait(_flows.values.map((flow) => flow.pending).whereType<Future<void>>());
    } finally {
      for (final flow in _flows.values) {
        flow.continuation = null;
      }
      _catalog._sessions.remove(this);
      await _changes.close();
    }
  }
}

/// A caller-owned input replacement boundary, independent of other consumers.
final class SourceSearchController implements SourceSearchReplacement {
  SourceSearchController._(this._catalog);

  final SourceCatalog _catalog;
  SourceSearchSession? _current;
  Future<void> _tail = Future<void>.value();
  bool _closed = false;

  /// Closes the previous query before starting a new global session.
  @override
  Future<SourceSearchSession> replaceGlobal(String query) =>
      _replace(() => _catalog.openGlobalSearch(query));

  /// Closes the previous inputs before starting a new local session.
  @override
  Future<SourceSearchSession> replaceLocal(SourceReference source, CatalogSearchInput input) =>
      _replace(() => _catalog.openLocalSearch(source, input));
  Future<SourceSearchSession> _replace(SourceSearchSession Function() create) {
    final result = _tail.then((_) async {
      if (_closed) throw const SourceClosed();
      await _current?.close();
      if (_closed) throw const SourceClosed();
      return _current = create();
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Prevents replacement and releases the current flow.
  @override
  Future<void> close() async {
    _closed = true;
    await _tail;
    await _current?.close();
  }
}

final class _SearchFlow {
  _SearchFlow(this.source);

  final SourceReference source;
  final List<CatalogTitlePreview> items = [];
  final cancellation = PluginCancellationController();
  bool retired = false;
  Object? continuation;
  bool hasMore = true;
  Future<void>? pending;
  SourceFailure<void>? failure;
  SourceEnvironment? environment;
  SourceSearchState get state => SourceSearchState(
    source: source,
    items: items,
    loading: pending != null,
    hasMore: hasMore,
    failure: failure,
    environment: environment,
  );
}
