import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';
import 'package:shinga/features/features.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays bookmark action buttons in the title detail menu.
class TitleDetailBookmarkActions extends StatefulWidget {
  /// Creates a [TitleDetailBookmarkActions] widget.
  const TitleDetailBookmarkActions({this.selectedBookmarkId, this.onSelected, super.key});

  /// Current local membership selection, supplied by the title consumer.
  final String? selectedBookmarkId;

  /// Optional membership action, without a fake hardcoded selection.
  final ValueChanged<String>? onSelected;

  @override
  State<TitleDetailBookmarkActions> createState() => _TitleDetailBookmarkActionsState();
}

class _TitleDetailBookmarkActionsState extends State<TitleDetailBookmarkActions>
    with SingleTickerProviderStateMixin {
  static const _itemHeight = 48.0;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<LibraryBookmark>>(
    stream: Dependencies.of(context).library.bookmarks.watch(),
    builder: (context, snapshot) {
      final bookmarks = snapshot.data ?? const <LibraryBookmark>[];
      final height = bookmarks.isEmpty
          ? 0.0
          : bookmarks.length * _itemHeight + (bookmarks.length - 1) * AppSpacing.s;

      return SizedBox(
        width: double.infinity,
        height: height,
        child: Flow(
          clipBehavior: Clip.none,
          delegate: _BookmarkActionsFlowDelegate(
            animation: _controller,
            itemHeight: _itemHeight,
          ),
          children: [
            for (final bookmark in bookmarks)
              TitleDetailBookmarkItem(
                bookmark: bookmark,
                isSelected: bookmark.id == widget.selectedBookmarkId,
                onSelected: widget.onSelected,
              ),
          ],
        ),
      );
    },
  );
}

/// Positions bookmark actions vertically and animates them in sequence.
class _BookmarkActionsFlowDelegate extends FlowDelegate {
  _BookmarkActionsFlowDelegate({
    required this.animation,
    required this.itemHeight,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final double itemHeight;

  @override
  BoxConstraints getConstraintsForChild(
    int index,
    BoxConstraints constraints,
  ) {
    return BoxConstraints(
      minHeight: itemHeight,
      maxHeight: itemHeight,
      maxWidth: constraints.maxWidth,
    );
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final childCount = context.childCount;
    if (childCount == 0) return;

    final step = childCount > 1 ? 0.5 / (childCount - 1) : 0.5;

    for (var index = 0; index < childCount; index++) {
      final childSize = context.getChildSize(index);
      if (childSize == null) continue;

      final reversedIndex = childCount - 1 - index;
      final start = reversedIndex * step;
      final end = start + 0.5;

      final progress = Curves.easeOutCubic.transform(
        Interval(start, end).transform(animation.value),
      );

      final y = index * (itemHeight + AppSpacing.s);
      final x = context.size.width - childSize.width;

      final slideX = childSize.width * 0.2 * (1 - progress);
      final slideY = itemHeight * 0.2 * (1 - progress);

      context.paintChild(
        index,
        opacity: progress,
        transform: Matrix4.translationValues(
          x + slideX,
          y + slideY,
          0,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BookmarkActionsFlowDelegate oldDelegate) {
    return oldDelegate.itemHeight != itemHeight;
  }
}

/// A single bookmark action.
class TitleDetailBookmarkItem extends StatelessWidget {
  /// Creates a [TitleDetailBookmarkItem] widget.
  const TitleDetailBookmarkItem({
    required this.bookmark,
    required this.isSelected,
    this.onSelected,
    super.key,
  });

  /// The bookmark represented by this action.
  final LibraryBookmark bookmark;

  /// Whether this bookmark is currently selected.
  final bool isSelected;

  /// Optional action supplied by the membership-aware consumer.
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) {
    final effectiveBgColor = bookmark.highlightColor;

    return Row(
      spacing: AppSpacing.m,
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SaChip(
          label: bookmark.i18n,
          color: effectiveBgColor,
          leadingIcon: isSelected ? const SaIconSource.material(Icons.check_rounded) : null,
          textStyle: AppTextStyle.bodyBold.copyWith(
            color: effectiveBgColor.foreground(context),
          ),
        ),
        SaFloatingActionButton(
          size: 48,
          backgroundColor: effectiveBgColor,
          onPressed: onSelected == null || isSelected ? null : () => onSelected!(bookmark.id),
          child: SaIcon(icon: bookmark.icon),
        ),
      ],
    );
  }
}
