import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/state/search_controller.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Incremental first pages grouped by source, without global pagination.
class GlobalSearchResults extends StatelessWidget {
  /// Receives the executed identity, never the subsequently edited text.
  const GlobalSearchResults({
    required this.state,
    required this.controller,
    required this.sourceName,
    required this.openSource,
    required this.onActivate,
    super.key,
  });

  /// Current displayed dataset.
  final SearchViewState state;

  /// Page-owned scroll state.
  final ScrollController controller;

  /// Resolves source labels at the page composition boundary.
  final String Function(SourceReference) sourceName;

  /// Opens one source's results.
  final void Function(SourceReference, String?) openSource;

  /// Activates a selected title.
  final void Function(CatalogTitlePreview) onActivate;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    if (state.results.isEmpty) {
      return SaStateMessage.empty(
        title: t.home.noSources.title,
        description: t.home.noSources.description,
      );
    }
    return CatalogTitles(
      items: state.results.expand((s) => s.items).toList(),
      child: CustomScrollView(
        controller: controller,
        key: ValueKey(state.dataset),
        slivers: [
          SliverList.builder(
            itemCount: state.results.length,
            itemBuilder: (context, index) {
              final source = state.results[index];
              final name = sourceName(source.source);
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.s,
                  children: [
                    SaListTile(
                      title: SaText(name, style: AppTextStyle.title),
                      trailing: const SaIcon(icon: SaIconSource.material(Icons.chevron_right)),
                      onTap: () => openSource(source.source, state.executedQuery),
                    ),
                    if (source.items.isNotEmpty)
                      CatalogTitleCarousel(items: source.items, onActivate: onActivate),
                    if (source.loading)
                      const LinearProgressIndicator()
                    else if (source.failure case SourceFailure<void>(:final reason))
                      SaStateMessage.error(
                        title: t.search.failed,
                        description: reason.toMessage(t).description,
                        compact: true,
                      )
                    else if (source.items.isEmpty)
                      SaStateMessage.empty(title: t.search.empty, compact: true),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Controlled local paging that forwards the source's real continuation state.
class LocalSearchResults extends StatelessWidget {
  /// Keeps display settings narrowly selected, outside the execution owner.
  const LocalSearchResults({
    required this.state,
    required this.controller,
    required this.loadMore,
    required this.onActivate,
    super.key,
  });

  /// Current source dataset and generation.
  final SearchViewState state;

  /// Page-owned scroll state.
  final ScrollController controller;

  /// Requests the next page for the displayed source and generation.
  final Future<void> Function(SourceReference, int) loadMore;

  /// Activates a selected title.
  final void Function(CatalogTitlePreview) onActivate;

  @override
  Widget build(BuildContext context) {
    if (state.results.isEmpty) return const Center(child: CircularProgressIndicator());
    final source = state.results.single;
    final t = Translations.of(context);
    final failure = source.failure?.reason;
    if (failure is SourceChanged && source.items.isEmpty) {
      return Center(
        child: SaStateMessage.error(
          title: t.search.failed,
          description: failure.toMessage(t).description,
        ),
      );
    }
    final messages = SaPagingMessages(
      emptyTitle: t.search.empty,
      errorTitle: t.search.failed,
      errorDescription: failure?.toMessage(t).description,
      retryLabel: t.common.retry,
    );

    return CatalogTitles(
      items: source.items,
      child: BlocSelector<AppSettingsCubit, AppSettingsState, TitleButtonStyle>(
        selector: (s) => s.settings.titleButtonStyle,
        builder: (_, style) {
          final isCardStyle = style == TitleButtonStyle.card;
          return CustomScrollView(
            controller: controller,
            key: ValueKey(state.dataset),
            slivers: [
              SaPagedSliver<CatalogTitlePreview>.grid(
                key: ValueKey(('grid', state.dataset)),
                items: source.items,
                isLoading: source.loading,
                hasNextPage: source.hasMore,
                error: failure is SourceChanged ? null : failure,
                onLoadMore: () => loadMore(source.source, state.dataset),
                messages: messages,
                padding: const EdgeInsets.all(AppSpacing.m),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: isCardStyle ? TitleCard.defaultWidth : TitleTile.maxWidth,
                  mainAxisSpacing: AppSpacing.s,
                  crossAxisSpacing: AppSpacing.s,
                  childAspectRatio: isCardStyle
                      ? TitleCard.defaultWidth / TitleCard.defaultHeight
                      : 1,
                  mainAxisExtent: !isCardStyle ? TitleTile.defaultHeight : null,
                ),
                itemBuilder: (context, item, index) => CatalogTitleButton(
                  key: ValueKey(item.reference),
                  item: item,
                  tile: !isCardStyle,
                  onActivate: onActivate,
                ),
                firstPageErrorBuilder: (_, _, retry) =>
                    _buildFirstPageErrorWidget(failure, retry, t),
              ),
              if (failure is SourceChanged)
                SliverToBoxAdapter(
                  child: SaStateMessage.error(
                    title: t.search.failed,
                    description: failure.toMessage(t).description,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFirstPageErrorWidget(
    SourceFailureReason? failure,
    VoidCallback retry,
    Translations t,
  ) => Center(
    child: SaStateMessage.error(
      title: t.search.failed,
      description: failure?.toMessage(t).description,
      buttonText: t.common.retry,
      onPressed: retry,
    ),
  );
}
