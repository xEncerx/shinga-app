import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/library/presentation/presentation.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Browses lazy bookmark caches with framework tabs and UUID-scoped scroll storage.
@RoutePage()
final class LibraryBrowserPage extends StatelessWidget {
  /// Keeps all dictionary and title reads behind the application boundary.
  const LibraryBrowserPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => LibraryBloc(
      directory: context.deps.library.store.watchDirectory,
      changes: context.deps.library.store.watchInvalidation,
      read: context.deps.library.store.readQuery,
      locale: LocaleSettings.currentLocale.languageCode,
    )..add(const LibraryStarted()),
    child: const _LibraryBody(),
  );
}

class _LibraryBody extends StatefulWidget {
  const _LibraryBody();

  @override
  State<_LibraryBody> createState() => _LibraryBodyState();
}

class _LibraryBodyState extends State<_LibraryBody> {
  String? _locale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Translations.of(context);
    final locale = LocaleSettings.currentLocale.languageCode;
    if (_locale != locale) {
      _locale = locale;
      context.read<LibraryBloc>().add(LibraryLocaleChanged(locale));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final owner = context.read<LibraryBloc>();
    return BlocListener<LibraryBloc, LibraryState>(
      listenWhen: (a, b) => a.errorSequence != b.errorSequence && b.error != null,
      listener: (context, state) => ScaffoldMessengerHelper.showError(
        context: context,
        title: t.library.errors.load,
        subtitle: state.error?.toMessage(t).description,
        actionLabel: t.common.retry,
        onAction: () => owner.add(const LibraryRetryRequested()),
      ),
      child: SaNavigationScaffold(
        appBar: AppBar(
          title: SaTextField(
            hintText: t.search.hint,
            prefixIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.search01)),
            onChanged: (text) => owner.add(LibrarySearchChanged(text)),
          ),
          actions: [
            SaIconButton(
              tooltip: t.library.conflicts.title,
              icon: const SaIcon(icon: SaIconSource.material(Icons.difference_outlined)),
              onPressed: () => context.router.root.push(ConflictReviewRoute()),
            ),
            const LibrarySortMenu(),
          ],
          actionsPadding: const EdgeInsets.only(right: AppSpacing.m),
        ),
        body:
            BlocSelector<
              LibraryBloc,
              LibraryState,
              (List<LibraryBookmark>, String?, LibraryBookmarksStatus)
            >(
              selector: (state) => (state.bookmarks, state.activeId, state.bookmarksStatus),
              builder: (_, selection) => _LibraryTabs(
                bookmarks: selection.$1,
                activeId: selection.$2,
                status: selection.$3,
              ),
            ),
      ),
    );
  }
}

class _LibraryTabs extends StatefulWidget {
  const _LibraryTabs({
    required this.bookmarks,
    required this.activeId,
    required this.status,
  });
  final List<LibraryBookmark> bookmarks;
  final String? activeId;
  final LibraryBookmarksStatus status;

  @override
  State<_LibraryTabs> createState() => _LibraryTabsState();
}

class _LibraryTabsState extends State<_LibraryTabs> {
  final _storage = PageStorageBucket();

  @override
  Widget build(BuildContext context) => PageStorage(
    bucket: _storage,
    child: DefaultTabController(
      key: ValueKey(widget.bookmarks.map((bookmark) => bookmark.id).join('/')),
      length: widget.bookmarks.length,
      initialIndex: widget.bookmarks.isEmpty
          ? 0
          : widget.bookmarks
                .indexWhere((bookmark) => bookmark.id == widget.activeId)
                .clamp(0, widget.bookmarks.length - 1),
      child: _LibraryTabContent(
        bookmarks: widget.bookmarks,
        activeId: widget.activeId,
        status: widget.status,
      ),
    ),
  );
}

class _LibraryTabContent extends StatefulWidget {
  const _LibraryTabContent({
    required this.bookmarks,
    required this.activeId,
    required this.status,
  });

  final List<LibraryBookmark> bookmarks;
  final String? activeId;
  final LibraryBookmarksStatus status;

  @override
  State<_LibraryTabContent> createState() => _LibraryTabContentState();
}

class _LibraryTabContentState extends State<_LibraryTabContent> {
  TabController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = DefaultTabController.of(context);
    if (identical(controller, _controller)) return;
    _controller?.removeListener(_selectBookmark);
    _controller = controller..addListener(_selectBookmark);
  }

  void _selectBookmark() {
    final index = _controller!.index;
    if (index >= widget.bookmarks.length) return;
    final id = widget.bookmarks[index].id;
    final owner = context.read<LibraryBloc>();
    if (owner.state.activeId != id) owner.add(LibraryBookmarkSelected(id));
  }

  @override
  void didUpdateWidget(_LibraryTabContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeId == oldWidget.activeId) return;
    final index = widget.bookmarks.indexWhere((bookmark) => bookmark.id == widget.activeId);
    if (index >= 0 && index != _controller!.index) _controller!.animateTo(index);
  }

  @override
  void dispose() {
    _controller?.removeListener(_selectBookmark);
    super.dispose();
  }

  void retry() => context.read<LibraryBloc>().add(const LibraryRetryRequested());

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final loading = switch (widget.status) {
      LibraryBookmarksStatus.initial ||
      LibraryBookmarksStatus.loading ||
      LibraryBookmarksStatus.recovering => true,
      _ => false,
    };

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: widget.bookmarks.isEmpty
                  ? const SizedBox.shrink()
                  : TabBar(
                      isScrollable: true,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
                      tabs: [
                        for (final bookmark in widget.bookmarks)
                          Tab(
                            key: ValueKey(bookmark.id),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: AppSpacing.s,
                              children: [
                                SaIcon(icon: bookmark.icon, color: Color(bookmark.argb)),
                                SaText(
                                  bookmark.i18n(t),
                                  style: AppTextStyle.body,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
              child: SaIconButton(
                tooltip: t.library.manager.title,
                icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.allBookmark)),
                onPressed: () => showSaAdaptiveSurface<void>(
                  context: context,
                  barrierLabel: t.common.close,
                  builder: (_) => LibraryBookmarkManager(library: context.deps.library),
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: widget.bookmarks.isNotEmpty
              ? TabBarView(
                  children: [
                    for (final bookmark in widget.bookmarks)
                      LibraryTab(key: ValueKey(bookmark.id), id: bookmark.id),
                  ],
                )
              : SafeArea(
                  top: false,
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : widget.status == LibraryBookmarksStatus.failure
                      ? SaStateMessage.error(
                          title: t.library.errors.load,
                          buttonText: t.common.retry,
                          onPressed: retry,
                        )
                      : SaStateMessage.empty(title: t.library.screen.empty),
                ),
        ),
      ],
    );
  }
}
