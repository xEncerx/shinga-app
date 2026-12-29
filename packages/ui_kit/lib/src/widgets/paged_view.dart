import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/theme/app_spacing.dart';
import 'package:ui_kit/src/widgets/loading_indicator.dart';
import 'package:ui_kit/src/widgets/state_message.dart';

/// Localized copy supplied by the owner of a paginated collection.
class SaPagingMessages {
  /// Creates a [SaPagingMessages] instance.
  const SaPagingMessages({
    required this.emptyTitle,
    required this.errorTitle,
    required this.retryLabel,
    this.emptyDescription,
    this.errorDescription,
  });

  /// The heading shown when the completed collection contains no items.
  final String emptyTitle;

  /// The heading shown when a request fails.
  final String errorTitle;

  /// The accessible label of the default retry button.
  final String retryLabel;

  /// Optional supporting copy for the empty collection.
  final String? emptyDescription;

  /// Optional supporting copy for a failed request.
  final String? errorDescription;
}

/// Builds an item whose index is in the collection, excluding separators.
typedef SaPagedItemBuilder<T> = Widget Function(BuildContext context, T item, int index);

/// Builds a failure state with an explicitly permitted retry action.
typedef SaPagedErrorBuilder = Widget Function(
  BuildContext context,
  Object error,
  VoidCallback retry,
);

/// A lazy, controlled paginated scroll view with a separate trailing status.
///
/// The caller owns all source state and must publish updated `items`,
/// `isLoading`, `error`, and `hasNextPage` before `onLoadMore` completes. The
/// supplied list is retained without copying: do not mutate it while mounted;
/// publish a replacement list instead. Use item keys and `findChildIndexCallback`
/// to preserve state across reordering.
///
/// Requests are serialized within this component, not across other consumers.
/// The source must also guard requests globally and ignore stale completions.
/// Automatic loading requires item-count progress after each request, preventing
/// a no-op callback from creating an infinite frame/request loop. A shorter list
/// rearms loading; use a new widget key when replacing a dataset at the same
/// length. Errors block automatic loading until an explicit retry.
///
/// Use [SaPagedSliver] inside an existing `CustomScrollView`. Refresh gestures
/// are supported only for a normal, vertical view; provide external refresh
/// controls for horizontal or reversed views.
///
/// Horizontal views display a persistent scrollbar and own a scroll controller
/// when one is not supplied. Sliver variants leave scrollbars to their viewport.
class SaPagedView<T> extends StatefulWidget {
  /// Creates a lazy list with either separators or fixed-size items.
  ///
  /// `separatorBuilder` cannot be combined with `itemExtent` or `prototypeItem`.
  const SaPagedView.list({
    required this.items,
    required this.isLoading,
    required this.hasNextPage,
    required this.onLoadMore,
    required this.itemBuilder,
    required this.messages,
    this.error,
    this.separatorBuilder,
    this.itemExtent,
    this.prototypeItem,
    this.padding = EdgeInsets.zero,
    this.scrollController,
    this.physics,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.cacheExtent,
    this.prefetchItemCount = 6,
    this.onRefresh,
    this.firstPageLoadingBuilder,
    this.emptyBuilder,
    this.nextPageLoadingBuilder,
    this.completedBuilder,
    this.firstPageErrorBuilder,
    this.nextPageErrorBuilder,
    this.findChildIndexCallback,
    super.key,
  }) : gridDelegate = null,
       assert(prefetchItemCount >= 0, 'prefetchItemCount must not be negative.'),
       assert(itemExtent == null || itemExtent > 0, 'itemExtent must be positive.'),
       assert(
         itemExtent == null || prototypeItem == null,
         'Provide either itemExtent or prototypeItem, not both.',
       ),
       assert(
         separatorBuilder == null || (itemExtent == null && prototypeItem == null),
         'Separators cannot be combined with itemExtent or prototypeItem.',
       ),
       assert(cacheExtent == null || cacheExtent >= 0, 'cacheExtent must not be negative.'),
       assert(
         onRefresh == null || (scrollDirection == Axis.vertical && !reverse),
         'Use external refresh controls for horizontal or reversed views.',
       );

  /// Creates a lazy grid with a full-cross-axis status outside the grid cells.
  const SaPagedView.grid({
    required this.items,
    required this.isLoading,
    required this.hasNextPage,
    required this.onLoadMore,
    required this.itemBuilder,
    required this.messages,
    required SliverGridDelegate this.gridDelegate,
    this.error,
    this.padding = EdgeInsets.zero,
    this.scrollController,
    this.physics,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.cacheExtent,
    this.prefetchItemCount = 6,
    this.onRefresh,
    this.firstPageLoadingBuilder,
    this.emptyBuilder,
    this.nextPageLoadingBuilder,
    this.completedBuilder,
    this.firstPageErrorBuilder,
    this.nextPageErrorBuilder,
    this.findChildIndexCallback,
    super.key,
  }) : separatorBuilder = null,
       itemExtent = null,
       prototypeItem = null,
       assert(prefetchItemCount >= 0, 'prefetchItemCount must not be negative.'),
       assert(cacheExtent == null || cacheExtent >= 0, 'cacheExtent must not be negative.'),
       assert(
         onRefresh == null || (scrollDirection == Axis.vertical && !reverse),
         'Use external refresh controls for horizontal or reversed views.',
       );

  /// The immutable-for-this-render collection, retained by reference.
  final List<T> items;

  /// Whether the caller is currently fetching data.
  final bool isLoading;

  /// Whether the source can supply another page.
  final bool hasNextPage;

  /// Fetches a page and publishes controlled state before completing.
  final Future<void> Function() onLoadMore;

  /// Builds only the items needed by the viewport and its cache.
  final SaPagedItemBuilder<T> itemBuilder;

  /// Supplies localized copy to the default empty and failure states.
  final SaPagingMessages messages;

  /// The caller-owned request failure; never inferred from a thrown callback.
  final Object? error;

  /// Builds gaps between list items, using the preceding item's index.
  final IndexedWidgetBuilder? separatorBuilder;

  /// Fixes each item's main-axis extent; cannot be combined with separators.
  final double? itemExtent;

  /// Measures item extent from a prototype; cannot be combined with separators.
  final Widget? prototypeItem;

  /// The grid's layout delegate, or null for a list.
  final SliverGridDelegate? gridDelegate;

  /// Insets the entire paginated region, including its status.
  final EdgeInsetsGeometry padding;

  /// Controls this view's scroll position.
  final ScrollController? scrollController;

  /// Overrides the view's scrolling behavior.
  final ScrollPhysics? physics;

  /// The main axis of the viewport.
  final Axis scrollDirection;

  /// Reverses the viewport, without changing logical item order.
  final bool reverse;

  /// The viewport's cache distance in logical pixels.
  final double? cacheExtent;

  /// Starts prefetch when a laid-out item is this close to the final item.
  ///
  /// The viewport cache participates in layout. Zero waits for the final item
  /// to be laid out; footer visibility also loads underfilled viewports.
  final int prefetchItemCount;

  /// Refreshes a normal vertical view through a `RefreshIndicator`.
  ///
  /// The caller owns resetting pagination and coordinating concurrent refresh
  /// and page requests. Unsupported directions require external controls.
  final Future<void> Function()? onRefresh;

  /// Overrides the initial loader, including the pending automatic first load.
  final WidgetBuilder? firstPageLoadingBuilder;

  /// Overrides the empty state, shown only when there are no more pages.
  final WidgetBuilder? emptyBuilder;

  /// Overrides the loading footer without replacing existing items.
  final WidgetBuilder? nextPageLoadingBuilder;

  /// Optionally builds a terminal footer after a nonempty collection.
  final WidgetBuilder? completedBuilder;

  /// Overrides the initial failure and receives a single-flight retry action.
  final SaPagedErrorBuilder? firstPageErrorBuilder;

  /// Overrides the failure footer without replacing existing items.
  final SaPagedErrorBuilder? nextPageErrorBuilder;

  /// Maps an item key to its current item index, excluding separators.
  final ChildIndexGetter? findChildIndexCallback;

  /// Keeps the optional internally owned horizontal controller alive.
  @override
  State<SaPagedView<T>> createState() => _SaPagedViewState<T>();

  Widget _build(BuildContext context, ScrollController? controller) {
    final Widget sliver;
    if (gridDelegate case final delegate?) {
      sliver = SaPagedSliver<T>.grid(
        items: items,
        isLoading: isLoading,
        hasNextPage: hasNextPage,
        onLoadMore: onLoadMore,
        itemBuilder: itemBuilder,
        messages: messages,
        gridDelegate: delegate,
        error: error,
        padding: padding,
        prefetchItemCount: prefetchItemCount,
        firstPageLoadingBuilder: firstPageLoadingBuilder,
        emptyBuilder: emptyBuilder,
        nextPageLoadingBuilder: nextPageLoadingBuilder,
        completedBuilder: completedBuilder,
        firstPageErrorBuilder: firstPageErrorBuilder,
        nextPageErrorBuilder: nextPageErrorBuilder,
        findChildIndexCallback: findChildIndexCallback,
      );
    } else {
      sliver = SaPagedSliver<T>.list(
        items: items,
        isLoading: isLoading,
        hasNextPage: hasNextPage,
        onLoadMore: onLoadMore,
        itemBuilder: itemBuilder,
        messages: messages,
        error: error,
        separatorBuilder: separatorBuilder,
        itemExtent: itemExtent,
        prototypeItem: prototypeItem,
        padding: padding,
        prefetchItemCount: prefetchItemCount,
        firstPageLoadingBuilder: firstPageLoadingBuilder,
        emptyBuilder: emptyBuilder,
        nextPageLoadingBuilder: nextPageLoadingBuilder,
        completedBuilder: completedBuilder,
        firstPageErrorBuilder: firstPageErrorBuilder,
        nextPageErrorBuilder: nextPageErrorBuilder,
        findChildIndexCallback: findChildIndexCallback,
      );
    }
    final view = CustomScrollView(
      controller: controller,
      physics: physics ?? (onRefresh == null ? null : const AlwaysScrollableScrollPhysics()),
      scrollDirection: scrollDirection,
      reverse: reverse,
      scrollBehavior: scrollDirection == Axis.horizontal
          ? ScrollConfiguration.of(context).copyWith(scrollbars: false)
          : null,
      scrollCacheExtent: cacheExtent == null ? null : ScrollCacheExtent.pixels(cacheExtent!),
      semanticChildCount: items.length,
      slivers: [sliver],
    );
    if (scrollDirection == Axis.horizontal) {
      return Scrollbar(controller: controller, thumbVisibility: true, child: view);
    }
    return onRefresh == null ? view : RefreshIndicator(onRefresh: onRefresh!, child: view);
  }
}

class _SaPagedViewState<T> extends State<SaPagedView<T>> {
  ScrollController? _ownedController;

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller =
        widget.scrollController ??
        (widget.scrollDirection == Axis.horizontal
            ? (_ownedController ??= ScrollController())
            : null);
    return widget._build(context, controller);
  }
}

/// A controlled lazy paginated region for an existing `CustomScrollView`.
///
/// The outer viewport owns axis, reversal, controller, physics, and refresh.
/// Other slivers may appear before and after this region. Loading demand is
/// local to this region, not the outer viewport's global scroll extent.
///
/// Lists are retained by reference, never copied. Publish immutable replacement
/// lists and update all controlled fields before `onLoadMore` completes. This
/// component serializes its own requests; the source must guard globally.
/// Automatic requests require item-count progress, or a shorter-list reset.
/// Use a new key to replace a same-length dataset. Errors require explicit retry.
class SaPagedSliver<T> extends StatefulWidget {
  /// Creates a lazy list with an independent status sliver.
  ///
  /// `separatorBuilder` cannot be combined with `itemExtent` or `prototypeItem`.
  const SaPagedSliver.list({
    required this.items,
    required this.isLoading,
    required this.hasNextPage,
    required this.onLoadMore,
    required this.itemBuilder,
    required this.messages,
    this.error,
    this.separatorBuilder,
    this.itemExtent,
    this.prototypeItem,
    this.padding = EdgeInsets.zero,
    this.prefetchItemCount = 6,
    this.firstPageLoadingBuilder,
    this.emptyBuilder,
    this.nextPageLoadingBuilder,
    this.completedBuilder,
    this.firstPageErrorBuilder,
    this.nextPageErrorBuilder,
    this.findChildIndexCallback,
    super.key,
  }) : gridDelegate = null,
       assert(prefetchItemCount >= 0, 'prefetchItemCount must not be negative.'),
       assert(itemExtent == null || itemExtent > 0, 'itemExtent must be positive.'),
       assert(
         separatorBuilder == null || (itemExtent == null && prototypeItem == null),
         'Separators cannot be combined with itemExtent or prototypeItem.',
       ),
       assert(
         itemExtent == null || prototypeItem == null,
         'Provide either itemExtent or prototypeItem, not both.',
       );

  /// Creates a lazy grid whose status occupies the entire cross axis.
  const SaPagedSliver.grid({
    required this.items,
    required this.isLoading,
    required this.hasNextPage,
    required this.onLoadMore,
    required this.itemBuilder,
    required this.messages,
    required SliverGridDelegate this.gridDelegate,
    this.error,
    this.padding = EdgeInsets.zero,
    this.prefetchItemCount = 6,
    this.firstPageLoadingBuilder,
    this.emptyBuilder,
    this.nextPageLoadingBuilder,
    this.completedBuilder,
    this.firstPageErrorBuilder,
    this.nextPageErrorBuilder,
    this.findChildIndexCallback,
    super.key,
  }) : separatorBuilder = null,
       itemExtent = null,
       prototypeItem = null,
       assert(prefetchItemCount >= 0, 'prefetchItemCount must not be negative.');

  /// The immutable-for-this-render collection, retained by reference.
  final List<T> items;

  /// Whether the source is fetching data.
  final bool isLoading;

  /// Whether the source can supply another page.
  final bool hasNextPage;

  /// Publishes the next controlled state before its future completes.
  final Future<void> Function() onLoadMore;

  /// Builds only items needed by the outer viewport and its cache.
  final SaPagedItemBuilder<T> itemBuilder;

  /// Supplies localized copy for default status widgets.
  final SaPagingMessages messages;

  /// The source-owned failure that blocks automatic requests.
  final Object? error;

  /// Builds separators using the preceding item's collection index.
  final IndexedWidgetBuilder? separatorBuilder;

  /// Fixes each item's main-axis extent; cannot be combined with separators.
  final double? itemExtent;

  /// Measures item extent from a prototype; cannot be combined with separators.
  final Widget? prototypeItem;

  /// Supplies grid geometry, or null for a list.
  final SliverGridDelegate? gridDelegate;

  /// Insets this region, including its status sliver.
  final EdgeInsetsGeometry padding;

  /// The number of items before the final laid-out item that triggers prefetch.
  ///
  /// Layout includes the outer viewport's cache. Zero waits for the final item;
  /// a visible footer separately requests pages to fill unused viewport space.
  final int prefetchItemCount;

  /// Overrides the initial or pending-first-request loader.
  final WidgetBuilder? firstPageLoadingBuilder;

  /// Overrides the state for an empty, completed source.
  final WidgetBuilder? emptyBuilder;

  /// Overrides the loading footer after existing items.
  final WidgetBuilder? nextPageLoadingBuilder;

  /// Optionally builds a terminal footer after existing items.
  final WidgetBuilder? completedBuilder;

  /// Overrides the initial failure and receives an explicit retry action.
  final SaPagedErrorBuilder? firstPageErrorBuilder;

  /// Overrides the trailing failure and receives an explicit retry action.
  final SaPagedErrorBuilder? nextPageErrorBuilder;

  /// Maps item keys to collection indices, excluding separator slots.
  final ChildIndexGetter? findChildIndexCallback;

  /// Keeps request serialization independent of list/grid layout changes.
  @override
  State<SaPagedSliver<T>> createState() => _SaPagedSliverState<T>();
}

class _SaPagedSliverState<T> extends State<SaPagedSliver<T>> {
  final GlobalKey _itemsKey = GlobalKey();
  bool _inFlight = false;
  bool _requestScheduled = false;
  bool _tailDemand = false;
  bool _footerDemand = false;
  int? _lastRequestedCount;

  @override
  void didUpdateWidget(covariant SaPagedSliver<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.length != oldWidget.items.length) {
      _tailDemand = false;
      _footerDemand = false;
      if (widget.items.length < oldWidget.items.length) {
        _lastRequestedCount = null;
      }
    }
  }

  void _didFinishLayout(int firstIndex, int lastIndex) {
    final itemIndex = widget.separatorBuilder == null ? lastIndex : lastIndex ~/ 2;
    _tailDemand =
        widget.items.isNotEmpty && itemIndex >= widget.items.length - 1 - widget.prefetchItemCount;
    if (_tailDemand) {
      _scheduleAutomaticLoad();
    }
  }

  bool get _itemsAreVisible {
    final renderObject = _itemsKey.currentContext?.findRenderObject();
    return renderObject is RenderSliver && (renderObject.geometry?.paintExtent ?? 0) > 0;
  }

  void _scheduleAutomaticLoad() {
    if (_requestScheduled ||
        !mounted ||
        _inFlight ||
        widget.isLoading ||
        widget.error != null ||
        !widget.hasNextPage ||
        _lastRequestedCount == widget.items.length) {
      return;
    }
    _requestScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestScheduled = false;
      if (!mounted || (!_footerDemand && !(_tailDemand && _itemsAreVisible))) {
        return;
      }
      unawaited(_loadMore());
    });
    // A future may settle after its caller's last rebuild has already painted.
    // Post-frame callbacks alone do not request that next frame.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _loadMore({bool retry = false}) async {
    if (_inFlight || widget.isLoading || (!widget.hasNextPage && !retry)) {
      return;
    }
    if (!retry && (widget.error != null || _lastRequestedCount == widget.items.length)) {
      return;
    }
    _inFlight = true;
    _lastRequestedCount = widget.items.length;
    try {
      await widget.onLoadMore();
    } on Object catch (error, stack) {
      // Failures belong to the controlled input. Surface callback contract
      // violations without inventing a second, competing error state.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'ui_kit pagination',
          context: ErrorDescription('while invoking onLoadMore'),
        ),
      );
    } finally {
      _inFlight = false;
      if (mounted) {
        _scheduleAutomaticLoad();
      }
    }
  }

  void _retry() => _loadMore(retry: true);

  int? _findSeparatedIndex(Key key) {
    final index = widget.findChildIndexCallback!(key);
    return index == null ? null : index * 2;
  }

  Widget _buildChild(BuildContext context, int index) {
    final separator = widget.separatorBuilder;
    if (separator != null && index.isOdd) {
      return separator(context, index ~/ 2);
    }
    final itemIndex = separator == null ? index : index ~/ 2;
    return widget.itemBuilder(context, widget.items[itemIndex], itemIndex);
  }

  Widget _buildItems() {
    final separated = widget.separatorBuilder != null;
    final delegate = _PagedChildDelegate(
      _buildChild,
      childCount: separated ? widget.items.length * 2 - 1 : widget.items.length,
      findChildIndexCallback: separated && widget.findChildIndexCallback != null
          ? _findSeparatedIndex
          : widget.findChildIndexCallback,
      semanticIndexCallback: separated ? _separatedSemanticIndex : _itemSemanticIndex,
      onLayout: _didFinishLayout,
    );
    if (widget.gridDelegate case final gridDelegate?) {
      return SliverGrid(key: _itemsKey, delegate: delegate, gridDelegate: gridDelegate);
    }
    if (widget.itemExtent case final itemExtent?) {
      return SliverFixedExtentList(key: _itemsKey, delegate: delegate, itemExtent: itemExtent);
    }
    if (widget.prototypeItem case final prototypeItem?) {
      return SliverPrototypeExtentList(
        key: _itemsKey,
        delegate: delegate,
        prototypeItem: prototypeItem,
      );
    }
    return SliverList(key: _itemsKey, delegate: delegate);
  }

  Widget _loading(BuildContext context) => const SaLoadingIndicator();

  Widget _empty(BuildContext context) => SaStateMessage.empty(
    title: widget.messages.emptyTitle,
    description: widget.messages.emptyDescription,
  );

  Widget _error(BuildContext context, Object error) {
    if (widget.items.isNotEmpty) {
      return Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: InkWell(
            onTap: widget.isLoading ? null : _retry,
            child: SaStateMessage.empty(
              title: widget.messages.errorTitle,
              description: widget.messages.errorDescription,
              compact: true,
            ),
          ),
        ),
      );
    }
    return SaStateMessage.error(
      title: widget.messages.errorTitle,
      description: widget.messages.errorDescription,
      buttonText: widget.messages.retryLabel,
      onPressed: widget.isLoading ? null : _retry,
    );
  }

  Widget? _buildStatus(BuildContext context) {
    final firstPage = widget.items.isEmpty;
    if (widget.isLoading) {
      return (firstPage ? widget.firstPageLoadingBuilder : widget.nextPageLoadingBuilder)?.call(
            context,
          ) ??
          _loading(context);
    }
    if (widget.error case final error?) {
      return (firstPage ? widget.firstPageErrorBuilder : widget.nextPageErrorBuilder)?.call(
            context,
            error,
            _retry,
          ) ??
          _error(context, error);
    }
    if (firstPage) {
      return widget.hasNextPage
          ? (widget.firstPageLoadingBuilder?.call(context) ?? _loading(context))
          : (widget.emptyBuilder?.call(context) ?? _empty(context));
    }
    return widget.hasNextPage ? null : widget.completedBuilder?.call(context);
  }

  Widget _buildStatusSliver(BuildContext context, Widget? status) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        // This footer belongs to this region, not to the end of the outer
        // viewport. A preceding or following sliver cannot manufacture demand.
        _footerDemand = constraints.scrollOffset == 0 && constraints.remainingPaintExtent > 0;
        if (_footerDemand) {
          _scheduleAutomaticLoad();
        }
        if (status == null) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        final horizontal = axisDirectionToAxis(constraints.axisDirection) == Axis.horizontal;
        final firstPage = widget.items.isEmpty;
        final double firstPageExtent;
        if (firstPage) {
          final padding = widget.padding.resolve(Directionality.of(context));
          final trailingPadding = switch (applyGrowthDirectionToAxisDirection(
            constraints.axisDirection,
            constraints.growthDirection,
          )) {
            AxisDirection.up => padding.top,
            AxisDirection.right => padding.right,
            AxisDirection.down => padding.bottom,
            AxisDirection.left => padding.left,
          };
          // SliverPadding already deducted the leading padding from the paint
          // extent, but its trailing padding is still part of the remainder.
          firstPageExtent = math.max(0, constraints.remainingPaintExtent - trailingPadding);
        } else {
          firstPageExtent = 0;
        }
        final child = Padding(padding: const EdgeInsets.all(AppSpacing.s16), child: status);
        return SliverToBoxAdapter(
          child: horizontal
              ? firstPage
                    ? SizedBox(
                        width: firstPageExtent,
                        // Initial messages may outgrow the cross-axis height.
                        child: Center(child: SingleChildScrollView(child: child)),
                      )
                    : ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.viewportMainAxisExtent,
                        ),
                        child: Center(widthFactor: 1, child: child),
                      )
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: firstPageExtent,
                  ),
                  child: Center(child: child),
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _buildStatus(context);
    return SliverPadding(
      padding: widget.padding,
      sliver: SliverMainAxisGroup(
        slivers: [
          if (widget.items.isNotEmpty) _buildItems(),
          _buildStatusSliver(context, status),
        ],
      ),
    );
  }
}

int? _separatedSemanticIndex(Widget child, int index) => index.isEven ? index ~/ 2 : null;

int _itemSemanticIndex(Widget child, int index) => index;

class _PagedChildDelegate extends SliverChildBuilderDelegate {
  const _PagedChildDelegate(
    super.builder, {
    required super.childCount,
    required super.findChildIndexCallback,
    required super.semanticIndexCallback,
    required this.onLayout,
  });

  final void Function(int firstIndex, int lastIndex) onLayout;

  @override
  void didFinishLayout(int firstIndex, int lastIndex) {
    onLayout(firstIndex, lastIndex);
  }
}
