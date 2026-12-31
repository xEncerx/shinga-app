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
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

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
          toolbarHeight: 32 + MediaQuery.textScalerOf(context).scale(24),
          titleSpacing: AppSpacing.s12,
          title: SaTextField(
            controller: _query,
            hintText: t.library.screen.search,
            textInputAction: TextInputAction.search,
            clearLabel: t.common.clear,
            suffixIcon: const LibrarySortMenu(),
            prefixIcon: const SaIcon(icon: AppIcons.search),
            onChanged: (text) => owner.add(LibrarySearchChanged(text)),
          ),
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
      animationDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : null,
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
        _BookmarkIsland(bookmarks: widget.bookmarks, activeId: widget.activeId),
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
                      ? const Center(child: SaLoadingIndicator())
                      : widget.status == LibraryBookmarksStatus.failure
                      ? SaStateMessage.error(
                          title: t.library.errors.load,
                          buttonText: t.common.retry,
                          onPressed: retry,
                        )
                      : SaStateMessage(title: t.library.screen.empty, icon: AppIcons.book),
                ),
        ),
      ],
    );
  }
}

class _BookmarkIsland extends StatefulWidget {
  const _BookmarkIsland({required this.bookmarks, required this.activeId});

  final List<LibraryBookmark> bookmarks;
  final String? activeId;

  @override
  State<_BookmarkIsland> createState() => _BookmarkIslandState();
}

class _BookmarkIslandState extends State<_BookmarkIsland> {
  final ValueNotifier<(bool, bool)> _edges = ValueNotifier((false, false));
  final GlobalKey<State<StatefulWidget>> _active = GlobalKey();
  static const _islandInset = 5.0;
  static const _indicatorInset = 9.0;

  @override
  void dispose() {
    _edges.dispose();
    super.dispose();
  }

  void _updateEdges(ScrollMetrics metrics) {
    final before = metrics.extentBefore > 0;
    final after = metrics.extentAfter > 0;
    _edges.value = metrics.axisDirection == AxisDirection.left ? (after, before) : (before, after);
  }

  bool _onLayout(ScrollMetricsNotification notification) {
    _updateEdges(notification.metrics);
    // TabBar follows taps and swipes; changed viewport or label widths need a fresh reveal.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _active.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.5);
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final colors = context.colors;
    final height = (28 + MediaQuery.textScalerOf(context).scale(20)).clamp(48.0, double.infinity);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
      child: SizedBox(
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              top: _islandInset,
              bottom: _islandInset,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.surfaceContainer,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: widget.bookmarks.isEmpty
                      ? const SizedBox.shrink()
                      : NotificationListener<ScrollMetricsNotification>(
                          onNotification: _onLayout,
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (event) {
                              _updateEdges(event.metrics);
                              return false;
                            },
                            child: ValueListenableBuilder(
                              valueListenable: _edges,
                              builder: (_, edges, child) => ShaderMask(
                                blendMode: BlendMode.dstIn,
                                shaderCallback: (bounds) => LinearGradient(
                                  colors: [
                                    if (edges.$1) Colors.transparent else Colors.white,
                                    Colors.white,
                                    Colors.white,
                                    if (edges.$2) Colors.transparent else Colors.white,
                                  ],
                                  stops: const [0, .08, .92, 1],
                                ).createShader(bounds),
                                child: child,
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) => TabBar(
                                  isScrollable: true,
                                  tabAlignment: TabAlignment.start,
                                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
                                  labelPadding: EdgeInsets.zero,
                                  indicator: ShapeDecoration(
                                    color: colors.primaryContainer,
                                    shape: const StadiumBorder(),
                                  ),
                                  indicatorPadding: const EdgeInsets.symmetric(
                                    vertical: _indicatorInset,
                                  ),
                                  indicatorWeight: 0,
                                  dividerHeight: 0,
                                  labelColor: colors.onPrimaryContainer,
                                  unselectedLabelColor: colors.onSurface,
                                  labelStyle: AppTextStyle.bodyMedium.emphasized,
                                  unselectedLabelStyle: AppTextStyle.bodyMedium,
                                  // The framework ink covers the entire 48dp target. Paint
                                  // feedback inside each label's inset stadium instead.
                                  overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                                  splashFactory: MediaQuery.disableAnimationsOf(context)
                                      ? NoSplash.splashFactory
                                      : _PillSplash(_indicatorInset, colors.onSurface),
                                  tabs: [
                                    for (final bookmark in widget.bookmarks)
                                      SizedBox(
                                        key: ValueKey(bookmark.id),
                                        height: height,
                                        child: _TabFeedback(
                                          inset: _indicatorInset,
                                          child: Row(
                                            key: bookmark.id == widget.activeId ? _active : null,
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: AppSpacing.s8,
                                            children: [
                                              SaIcon(
                                                icon: bookmark.icon,
                                                size: 20,
                                                color: Color(bookmark.argb),
                                              ),
                                              ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  maxWidth: constraints.maxWidth * .65,
                                                ),
                                                child: SaText(
                                                  bookmark.i18n(t),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
                SizedBox.square(
                  dimension: 48,
                  child: SaIconButton.standard(
                    tooltip: t.library.manager.title,
                    icon: const SaIconSource.huge(HugeIconsStrokeRounded.filterHorizontal),
                    onPressed: () => showSaAdaptiveSurface<void>(
                      context: context,
                      barrierLabel: t.common.close,
                      builder: (_) => LibraryBookmarkManager(library: context.deps.library),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// TabBar's ink is behind its indicator. Confine the native ripple to the same stadium.
class _PillSplash extends InteractiveInkFeatureFactory {
  const _PillSplash(this.inset, this.ink);

  final double inset;
  final Color ink;

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) => InkRipple(
    controller: controller,
    referenceBox: referenceBox,
    position: position,
    color: ink.withValues(alpha: .08),
    textDirection: textDirection,
    containedInkWell: true,
    rectCallback: () => EdgeInsets.symmetric(vertical: inset).deflateRect(
      rectCallback?.call() ?? Offset.zero & referenceBox.size,
    ),
    customBorder: const StadiumBorder(),
    onRemoved: onRemoved,
  );
}

/// Mirrors feedback only. TabBar retains all gestures, focus, semantics and activation.
class _TabFeedback extends StatefulWidget {
  const _TabFeedback({required this.inset, required this.child});

  final double inset;
  final Widget child;

  @override
  State<_TabFeedback> createState() => _TabFeedbackState();
}

class _TabFeedbackState extends State<_TabFeedback> {
  bool _hover = false;
  int? _pointer;

  @override
  Widget build(BuildContext context) {
    final focused = Focus.of(context).hasFocus;
    // Keep an immediate state layer visible even over the opaque selected indicator.
    final pressed = _pointer != null;
    final color = context.colors.onSurface;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => setState(() => _pointer = event.pointer),
        onPointerUp: _release,
        onPointerCancel: _release,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: widget.inset),
          child: AnimatedContainer(
            curve: AppMotion.curve,
            duration: pressed ? Duration.zero : AppMotion.feedback(context),
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(
                  color: focused ? context.colors.primary : Colors.transparent,
                  width: 2,
                ),
              ),
              color: color.withValues(
                alpha: pressed
                    ? .14
                    : focused
                    ? .10
                    : _hover
                    ? .08
                    : 0,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
            alignment: Alignment.center,
            child: widget.child,
          ),
        ),
      ),
    );
  }

  void _release(PointerEvent event) {
    if (event.pointer == _pointer) setState(() => _pointer = null);
  }
}
