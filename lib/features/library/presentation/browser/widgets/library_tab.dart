import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/router/app_router.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/presentation.dart';
import 'package:shinga/features/library/presentation/widgets/conflict_action.dart';
import 'package:shinga/features/settings/settings.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays a bookmark's paginated library entries.
final class LibraryTab extends StatefulWidget {
  /// Creates a bookmark's library view.
  const LibraryTab({required this.id, super.key});

  /// Persisted bookmark UUID.
  final String id;

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  final _scroll = ScrollController();
  final ValueNotifier<bool> _showUp = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final visible =
        _scroll.hasClients &&
        _scroll.position.hasViewportDimension &&
        _scroll.position.viewportDimension > 0 &&
        _scroll.offset > _scroll.position.viewportDimension * 3;
    if (_showUp.value != visible) _showUp.value = visible;
  }

  bool _onMetricsChanged(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return false;
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _showUp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocSelector<LibraryBloc, LibraryState, (LibraryTabState?, bool, bool)>(
      selector: (state) => (
        state.tabs[widget.id],
        state.tabs[widget.id]?.request?.query.text.isNotEmpty ?? false,
        state.activeId == widget.id,
      ),
      builder: (_, selection) {
        final cache = selection.$1;
        if (cache == null) {
          return const SafeArea(
            top: false,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return Stack(
          children: [
            NotificationListener<ScrollMetricsNotification>(
              onNotification: _onMetricsChanged,
              child: BlocSelector<AppSettingsCubit, AppSettingsState, TitleButtonStyle>(
                selector: (state) => state.settings.titleButtonStyle,
                builder: (context, style) => LibraryTabResults(
                  scrollController: _scroll,
                  bookmarkId: widget.id,
                  cache: cache,
                  style: style,
                  searching: selection.$2,
                  active: selection.$3,
                  onFailureRetry: () =>
                      context.read<LibraryBloc>().add(const LibraryRetryRequested()),
                ),
              ),
            ),
            if (selection.$3)
              Positioned(
                right: AppSpacing.m,
                bottom: AppSpacing.m,
                child: SafeArea(
                  top: false,
                  child: ValueListenableBuilder(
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
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Displays a bookmark's paginated library entries.
class LibraryTabResults extends StatelessWidget {
  /// Creates the results view for a bookmark.
  const LibraryTabResults({
    required this.scrollController,
    required this.bookmarkId,
    required this.cache,
    required this.style,
    required this.searching,
    required this.active,
    required this.onFailureRetry,
    super.key,
  });

  /// Controls the bookmark's scroll position.
  final ScrollController scrollController;

  /// Identifies the bookmark for paging and scroll restoration.
  final String bookmarkId;

  /// Holds the bookmark's loaded entries and request state.
  final LibraryTabState cache;

  /// Determines how each entry is displayed.
  final TitleButtonStyle style;

  /// Distinguishes an empty search result from an empty bookmark.
  final bool searching;

  /// Enables paging and retry only for the selected bookmark.
  final bool active;

  /// Retries the current failed request.
  final VoidCallback onFailureRetry;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final entries = cache.page?.entries ?? const <LibraryCard>[];
    final indices = {for (final (index, entry) in entries.indexed) ValueKey(entry.id): index};
    final card = style == TitleButtonStyle.card;
    final safePadding = MediaQuery.paddingOf(context);

    return CustomScrollView(
      key: PageStorageKey(bookmarkId),
      controller: scrollController,
      slivers: [
        SaPagedSliver<LibraryCard>.grid(
          key: ValueKey(cache.dataset),
          items: entries,
          isLoading: cache.loading || (cache.page == null && cache.error == null),
          hasNextPage: active && (cache.page?.hasMore ?? false),
          error: cache.error,
          onLoadMore: () {
            final done = Completer<void>();
            context.read<LibraryBloc>().add(LibraryNextPageRequested(bookmarkId, done));
            return done.future;
          },
          messages: SaPagingMessages(
            emptyTitle: searching ? t.library.screen.noMatches : t.library.screen.empty,
            errorTitle: t.library.errors.load,
            retryLabel: t.common.retry,
          ),
          emptyBuilder: (_) => SaStateMessage.empty(
            title: searching ? t.library.screen.noMatches : t.library.screen.empty,
          ),
          firstPageErrorBuilder: (_, _, _) => SaStateMessage.error(
            title: t.library.errors.load,
            description: cache.error?.toMessage(t).description,
            buttonText: t.common.retry,
            onPressed: active && !cache.loading ? onFailureRetry : null,
          ),
          nextPageErrorBuilder: (_, _, _) => Material(
            type: MaterialType.transparency,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: InkWell(
                onTap: active && !cache.loading ? onFailureRetry : null,
                child: SaStateMessage.empty(
                  title: t.library.errors.load,
                  description: cache.error?.toMessage(t).description,
                  compact: true,
                ),
              ),
            ),
          ),
          findChildIndexCallback: (key) => indices[key],
          padding: EdgeInsets.fromLTRB(
            AppSpacing.m + safePadding.left,
            AppSpacing.m,
            AppSpacing.m + safePadding.right,
            AppSpacing.m + safePadding.bottom,
          ),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: card ? TitleCard.defaultWidth : TitleTile.maxWidth,
            mainAxisSpacing: AppSpacing.s,
            crossAxisSpacing: AppSpacing.s,
            childAspectRatio: card ? TitleCard.defaultWidth / TitleCard.defaultHeight : 1,
            mainAxisExtent: card ? null : TitleTile.defaultHeight,
          ),
          itemBuilder: (context, entry, _) {
            final name = entry.title;
            final cover = LibraryCoverImage(
              cover: entry.cover,
              entryId: entry.id,
              thumbnailFirst: true,
              borderRadius: BorderRadius.circular(card ? AppRadius.card - AppSpacing.s : 0),
            );
            void open() =>
                context.router.push(TitleDetailRoute(target: TitleDetailTarget.saved(entry.id)));
            final button = card
                ? TitleCard(cover: cover, previewName: name, onTap: open)
                : TitleTile(
                    cover: cover,
                    previewName: name,
                    onTap: open,
                  );
            final source = entry.conflict;
            return KeyedSubtree(
              key: ValueKey(entry.id),
              child: source == null ? button : ConflictAction(source: source, child: button),
            );
          },
        ),
      ],
    );
  }
}
