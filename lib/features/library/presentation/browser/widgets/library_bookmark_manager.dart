import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/features/library/presentation/presentation.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits the dictionary only after its current subscription supplies a snapshot.
final class LibraryBookmarkManager extends StatefulWidget {
  /// Uses atomic application operations rather than assembling transactions in UI.
  const LibraryBookmarkManager({required this.library, super.key});

  /// Lifetime-owned application API.
  final LibraryApplication library;

  @override
  State<LibraryBookmarkManager> createState() => _LibraryBookmarkManagerState();
}

class _LibraryBookmarkManagerState extends State<LibraryBookmarkManager> {
  late BookmarkManagerCubit _owner = BookmarkManagerCubit(widget.library.store);
  final _defaultSession = Object();
  ({List<LibraryBookmark> rows, int index})? _dragStart;
  int _listGeneration = 0;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(LibraryBookmarkManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.library, widget.library)) {
      unawaited(_owner.close());
      _owner = BookmarkManagerCubit(widget.library.store);
    }
  }

  @override
  void dispose() {
    unawaited(_owner.close());
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _edit([LibraryBookmark? bookmark]) {
    final owner = _owner;
    return showSaAdaptiveSurface<void>(
      context: context,
      barrierLabel: Translations.of(context).common.close,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: LibraryBookmarkEditor(
          bookmark: bookmark,
        ),
      ),
    );
  }

  void _move(List<LibraryBookmark> values, int from, int to) {
    if (_owner.state.observation is! BookmarkObservation$Ready ||
        _owner.state.mutation is BookmarkMutation$Pending ||
        !identical(values, _owner.state.items) ||
        to < 0 ||
        to >= values.length ||
        from == to) {
      return;
    }
    final reordered = values.toList();
    reordered.insert(to, reordered.removeAt(from));
    unawaited(_owner.reorder(reordered));
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    final managerT = t.library.manager;
    final commonT = t.common;
    return BlocConsumer<BookmarkManagerCubit, BookmarkManagerState>(
      bloc: _owner,
      listener: (_, state) {
        if (_dragStart != null && !identical(_dragStart!.rows, state.items)) {
          // A same-length replacement does not cancel Flutter's drag proxy. Retire
          // the old list before it can reparent the dragged row at its new index.
          _listGeneration++;
          _dragStart = null;
        }
      },
      builder: (_, state) {
        final ready = state.observation is BookmarkObservation$Ready;
        final values = state.items;
        final mutation = state.mutation;
        final busy = mutation is BookmarkMutation$Pending || !ready;
        final hasList = values.isNotEmpty;
        return SaAdaptiveSurface(
          title: managerT.title,
          closeLabel: commonT.close,
          actions: [
            if (mutation is BookmarkMutation$ReorderFailure ||
                mutation is BookmarkMutation$Failure &&
                    identical(mutation.session, _defaultSession))
              Semantics(
                liveRegion: true,
                child: SaText(
                  t.library.errors.saveBookmark,
                  style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                ),
              ),
            if (mutation is BookmarkMutation$ReorderFailure && ready)
              SaButton.text(onPressed: _owner.retryReorder, label: SaText(commonT.retry)),
            if (state.observation is BookmarkObservation$Failure && hasList)
              SaButton.text(onPressed: _owner.observe, label: SaText(commonT.retry)),
          ],
          contentIsScrollable: hasList || ready,
          content: state.observation is BookmarkObservation$Failure && !hasList
              ? SaStateMessage.error(
                  title: t.library.errors.load,
                  buttonText: t.common.retry,
                  onPressed: _owner.observe,
                  compact: true,
                )
              : !ready && !hasList
              ? const Center(child: SaLoadingIndicator())
              : ReorderableListView.builder(
                  key: ValueKey(_listGeneration),
                  scrollController: _scroll,
                  footer: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.s8),
                    child: SaListTile(
                      constraints: const BoxConstraints(minHeight: 48),
                      leading: SaIcon(icon: AppIcons.add, color: context.colors.primary),
                      title: SaText(managerT.add),
                      enabled: !busy,
                      onTap: _edit,
                    ),
                  ),
                  shrinkWrap: true,
                  primary: false,
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.all(AppSpacing.s12),
                  autoScrollerVelocityScalar: 30,
                  itemCount: values.length,
                  onReorderStart: (index) => _dragStart = (rows: values, index: index),
                  onReorderEnd: (slot) {
                    // A no-op insertion has no onReorderItem callback. Otherwise the
                    // original snapshot must survive until the drop animation finishes.
                    final from = _dragStart?.index;
                    if (from != null && (slot == from || slot == from + 1)) _dragStart = null;
                  },
                  onReorderItem: (from, to) {
                    final start = _dragStart;
                    _dragStart = null;
                    _move(start?.rows ?? values, from, to);
                  },
                  itemBuilder: (context, index) {
                    final bookmark = values[index];
                    final name = bookmark.i18n(t);
                    final selected = state.directory?.selected == bookmark.id;
                    final tooltipsT = managerT.tooltips;
                    return SaListGroup.row(
                      index: index,
                      count: values.length,
                      key: ValueKey(bookmark.id),
                      child: SaListTile(
                        enabled: !busy,
                        contentPadding: const EdgeInsetsDirectional.fromSTEB(
                          AppSpacing.s16,
                          AppSpacing.s6,
                          AppSpacing.s4,
                          AppSpacing.s6,
                        ),
                        leading: SaIcon(icon: bookmark.icon, color: Color(bookmark.argb)),
                        title: SaText(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                        onTap: () => _edit(bookmark),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox.square(
                              dimension: 48,
                              child: SaIconButton.standard(
                                tooltip: selected
                                    ? tooltipsT.defaultBookmark(name: name)
                                    : tooltipsT.openByDefault(name: name),
                                isSelected: selected,
                                onPressed: busy
                                    ? null
                                    : () => _owner.selectDefault(_defaultSession, bookmark.id),
                                style: selected
                                    ? ButtonStyle(
                                        iconColor: WidgetStatePropertyAll(context.colors.primary),
                                      )
                                    : null,
                                icon:
                                    (selected ? BookmarkIcon.star : BookmarkIcon.starOutline).icon,
                              ),
                            ),
                            _ReorderHandle(
                              index: index,
                              count: values.length,
                              name: name,
                              enabled: !busy && values.length > 1,
                              move: (to) => _move(values, index, to),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _ReorderHandle extends StatefulWidget {
  const _ReorderHandle({
    required this.index,
    required this.count,
    required this.name,
    required this.enabled,
    required this.move,
  });

  final int index;
  final int count;
  final String name;
  final bool enabled;
  final ValueChanged<int> move;

  @override
  State<_ReorderHandle> createState() => _ReorderHandleState();
}

class _ReorderHandleState extends State<_ReorderHandle> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final index = widget.index;
    final up = widget.enabled && index > 0;
    final down = widget.enabled && index < widget.count - 1;
    return CallbackShortcuts(
      bindings: {
        if (up) const SingleActivator(LogicalKeyboardKey.arrowUp): () => widget.move(index - 1),
        if (down) const SingleActivator(LogicalKeyboardKey.arrowDown): () => widget.move(index + 1),
      },
      child: Focus(
        skipTraversal: !widget.enabled,
        onFocusChange: (value) => setState(() => _focused = value),
        child: Semantics(
          label: widget.name,
          enabled: widget.enabled,
          customSemanticsActions: {
            if (up) CustomSemanticsAction(label: t.common.moveUp): () => widget.move(index - 1),
            if (down) CustomSemanticsAction(label: t.common.moveDown): () => widget.move(index + 1),
          },
          child: Tooltip(
            message: t.library.manager.reorder,
            child: ReorderableDragStartListener(
              enabled: widget.enabled,
              index: index,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: _focused ? Border.all(color: context.colors.primary, width: 2) : null,
                ),
                child: const SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.dragDropHorizontal),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
