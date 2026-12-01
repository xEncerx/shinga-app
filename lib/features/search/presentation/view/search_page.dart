import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/state/search_controller.dart';
import 'package:shinga/features/search/presentation/widgets/filters/search_filters_surface.dart';
import 'package:shinga/features/search/presentation/widgets/search_app_bar.dart';
import 'package:shinga/features/search/presentation/widgets/search_history.dart';
import 'package:shinga/features/search/presentation/widgets/search_results.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared search route with independent global and source execution owners.
@RoutePage()
class SearchPage extends StatelessWidget {
  /// A source selects local search; a nonblank initial query executes immediately.
  const SearchPage({this.source, this.initialQuery, super.key});

  /// Null selects explicit-submit global search.
  final SourceReference? source;

  /// Executed query passed by source-group navigation.
  final String? initialQuery;
  @override
  Widget build(BuildContext context) => SearchSurface(
    source: source,
    initialQuery: initialQuery,
    executeInitialQuery: true,
    onTitle: (item) =>
        context.router.push(TitleDetailRoute(target: TitleDetailTarget.source(item.reference))),
    onSource: (source, query) =>
        context.router.push(SearchRoute(source: source, initialQuery: query)),
  );
}

/// A retained search entry with caller-owned navigation intents.
class SearchSurface extends StatelessWidget {
  /// Seeds an optional draft separately from executing it.
  const SearchSurface({
    required this.onTitle,
    required this.onSource,
    this.source,
    this.initialQuery,
    this.executeInitialQuery = false,
    super.key,
  });

  /// Optional source scope.
  final SourceReference? source;

  /// Suggested or executed initial query.
  final String? initialQuery;

  /// Whether to execute the initial query immediately.
  final bool executeInitialQuery;

  /// Activates a title selected from results.
  final void Function(CatalogTitlePreview) onTitle;

  /// Opens a source group using its executed query.
  final void Function(SourceReference, String?) onSource;

  @override
  Widget build(BuildContext context) => BlocProvider<SearchCubit>(
    create: (_) {
      final deps = context.deps;
      final owner = source == null
          ? GlobalSearchCubit(deps.sourceCatalog, deps.searchHistory)
          : SourceSearchCubit(deps.sourceCatalog, deps.searchHistory, source!);
      if (executeInitialQuery && (initialQuery?.trim().isNotEmpty ?? false)) {
        owner.observe(owner.submit(initialQuery));
      } else if (initialQuery != null) {
        owner.prefill(initialQuery!);
      }
      return owner;
    },
    child: _SearchBody(
      source: source,
      initialQuery: initialQuery,
      onTitle: onTitle,
      onSource: onSource,
    ),
  );
}

class _SearchBody extends StatefulWidget {
  const _SearchBody({
    required this.source,
    required this.initialQuery,
    required this.onTitle,
    required this.onSource,
  });

  final SourceReference? source;
  final String? initialQuery;
  final void Function(CatalogTitlePreview) onTitle;
  final void Function(SourceReference, String?) onSource;

  @override
  State<_SearchBody> createState() => _SearchBodyState();
}

class _SearchBodyState extends State<_SearchBody> {
  late final TextEditingController _query = TextEditingController(text: widget.initialQuery ?? '');
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<bool> _showUp = ValueNotifier(false);
  late SearchCubit _owner;
  bool _filtersOpened = false;
  bool _openingFilters = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _owner = context.read<SearchCubit>();
  }

  void _onScroll() {
    final visible =
        _scroll.hasClients &&
        _scroll.position.viewportDimension > 0 &&
        _scroll.offset > _scroll.position.viewportDimension * 3;
    if (_showUp.value != visible) _showUp.value = visible;
  }

  Future<void> _back() async {
    unawaited(_owner.capture());
    await context.router.maybePop();
  }

  void _activate(CatalogTitlePreview item) {
    unawaited(_owner.capture());
    widget.onTitle(item);
  }

  Future<void> _filters() async {
    if (_openingFilters || _owner is! SourceSearchCubit) return;
    _openingFilters = true;
    try {
      final owner = _owner as SourceSearchCubit;
      final applied = CatalogSearchInput(
        values: owner.state.appliedValues,
        sort: owner.state.appliedSort,
      );
      final initialDefaults = !_filtersOpened && applied.values.isEmpty && applied.sort == null;
      final draft = await showSaAdaptiveSurface<CatalogSearchInput>(
        context: context,
        barrierLabel: Translations.of(context).common.close,
        builder: (_) => SearchFiltersSurface(
          loadSchema: owner.schema,
          applied: applied,
          initialDefaults: initialDefaults,
          onReady: () => _filtersOpened = true,
        ),
      );
      if (draft != null && mounted) await owner.apply(draft);
    } finally {
      _openingFilters = false;
    }
  }

  @override
  void dispose() {
    _owner.observe(_owner.capture());
    _query.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _showUp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _owner.observe(_owner.capture());
    },
    child: ScaffoldMessenger(
      child: Scaffold(
        appBar: SearchAppBar(
          controller: _query,
          onChanged: _owner.edit,
          onSubmit: () => _owner.observe(_owner.submit(_query.text)),
          onBack: () => _owner.observe(_back()),
          onFilters: widget.source == null ? null : () => _owner.observe(_filters()),
        ),
        floatingActionButton: ValueListenableBuilder(
          valueListenable: _showUp,
          builder: (_, show, _) => AnimatedScale(
            scale: show ? 1.0 : 0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: SaFloatingActionButton(
              onPressed: () => _scroll.animateTo(
                0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
              ),
              child: const SaIcon(icon: SaIconSource.material(Icons.arrow_upward)),
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: BlocListener<SearchCubit, SearchViewState>(
              listenWhen: (previous, current) =>
                  previous.historyFailure != current.historyFailure &&
                  current.historyFailure != null,
              listener: (context, state) {
                if (ModalRoute.of(context)?.isCurrent != true) return;
                ScaffoldMessengerHelper.showMessage(
                  context: context,
                  title: Translations.of(context).search.history.failure,
                );
              },
              child: BlocConsumer<SearchCubit, SearchViewState>(
                listenWhen: (previous, current) => previous.dataset != current.dataset,
                listener: (context, state) {
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                  _showUp.value = false;
                },
                builder: (context, state) {
                  if (state.replacing) return const Center(child: CircularProgressIndicator());
                  if (state.input == null) {
                    return SearchHistory(
                      entries: state.history,
                      onSelected: (query) {
                        _query.text = query;
                        _owner.observe(_owner.submit(query));
                      },
                      onDelete: (query) => _owner.observe(_owner.deleteHistory(query)),
                      onClear: () => _owner.observe(_owner.clearHistory()),
                    );
                  }
                  if (state.failure case final failure?) {
                    return SaStateMessage.error(
                      title: Translations.of(context).search.failed,
                      description: failure.toMessage(Translations.of(context)).description,
                      buttonText: Translations.of(context).common.retry,
                      onPressed: () => _owner.observe(_owner.execute()),
                    );
                  }
                  return widget.source == null
                      ? GlobalSearchResults(
                          state: state,
                          controller: _scroll,
                          onActivate: _activate,
                          sourceName: (source) =>
                              context.deps.pluginManager.installed
                                  .where((plugin) => plugin.reference == source)
                                  .firstOrNull
                                  ?.manifest
                                  .name ??
                              source.pluginId,
                          openSource: (source, query) {
                            unawaited(_owner.capture());
                            widget.onSource(source, query);
                          },
                        )
                      : LocalSearchResults(
                          state: state,
                          controller: _scroll,
                          onActivate: _activate,
                          loadMore: _owner.loadMore,
                        );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
