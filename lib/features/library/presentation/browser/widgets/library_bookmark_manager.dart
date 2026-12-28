import 'dart:async';

import 'package:auto_route/auto_route.dart';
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
    if (_owner.state.mutation is BookmarkMutation$Pending ||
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

    return BlocConsumer<BookmarkManagerCubit, BookmarkManagerState>(
      bloc: _owner,
      listenWhen: (previous, current) => previous.mutation != current.mutation,
      listener: (context, state) {
        if (state.mutation is BookmarkMutation$ReorderFailure) {
          ScaffoldMessengerHelper.showError(
            context: context,
            title: t.library.errors.saveBookmark,
            actionLabel: t.common.retry,
            onAction: () => unawaited(_owner.retryReorder()),
          );
        }
      },
      builder: (_, state) {
        final ready = state.observation is BookmarkObservation$Ready;
        final values = state.items;
        final mutation = state.mutation;
        final busy = mutation is BookmarkMutation$Pending || !ready;
        final hasList = values.isNotEmpty;
        return SaAdaptiveSurface(
          title: t.library.manager.title,
          closeLabel: t.common.close,
          actions: [
            if (ready &&
                mutation is BookmarkMutation$Failure &&
                identical(mutation.session, _defaultSession))
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: SaText(
                    t.library.errors.saveBookmark,
                    style: AppTextStyle.body.copyWith(color: context.colors.error),
                  ),
                ),
              ),
            if (state.observation is BookmarkObservation$Failure && hasList)
              SaTextButton(onPressed: _owner.observe, child: SaText(t.common.retry)),
            SaTextButton(
              onPressed: busy ? null : _edit,
              child: SaText(t.common.add),
            ),
          ],
          contentIsScrollable: hasList,
          content: state.observation is BookmarkObservation$Failure && !hasList
              ? SaStateMessage.error(
                  title: t.library.errors.load,
                  buttonText: t.common.retry,
                  onPressed: _owner.observe,
                  compact: true,
                )
              : !ready && !hasList
              ? const Center(child: CircularProgressIndicator())
              : values.isEmpty
              ? SaStateMessage.empty(title: t.common.none)
              : ReorderableListView.builder(
                  shrinkWrap: true,
                  primary: false,
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.all(AppSpacing.m),
                  autoScrollerVelocityScalar: 30,
                  itemCount: values.length,
                  onReorderItem: (from, to) => _move(values, from, to),
                  itemBuilder: (context, index) {
                    final bookmark = values[index];
                    final name = bookmark.i18n(t);
                    final selected = state.directory?.selected == bookmark.id;
                    return Padding(
                      key: ValueKey(bookmark.id),
                      padding: const EdgeInsets.only(bottom: AppSpacing.s),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            spacing: AppSpacing.s,
                            children: [
                              SaIcon(icon: bookmark.icon, color: Color(bookmark.argb)),
                              Expanded(child: SaText(name, style: AppTextStyle.titleM)),
                              Tooltip(
                                message: t.library.manager.reorder,
                                child: ReorderableDragStartListener(
                                  enabled: !busy,
                                  index: index,
                                  child: Padding(
                                    padding: const EdgeInsets.all(AppSpacing.m)
                                        .copyWith(right: AppSpacing.s),
                                    child: const SaIcon(
                                      icon: SaIconSource.huge(
                                        HugeIconsStrokeRounded.dragDropHorizontal,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            alignment: WrapAlignment.end,
                            children: [
                              SaIconButton(
                                tooltip: t.library.manager.tooltips.openByDefault(name: name),
                                isSelected: selected,
                                onPressed: busy
                                    ? null
                                    : () => unawaited(
                                        _owner.selectDefault(_defaultSession, bookmark.id),
                                      ),
                                icon: selected
                                    ? const SaIcon(icon: SaIconSource.material(Icons.star))
                                    : const SaIcon(icon: SaIconSource.material(Icons.star_border)),
                              ),
                              SaIconButton(
                                tooltip: t.common.moveUp,
                                onPressed: busy || index == 0
                                    ? null
                                    : () => _move(values, index, index - 1),
                                icon: const SaIcon(
                                  icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowUp01),
                                ),
                              ),
                              SaIconButton(
                                tooltip: t.common.moveDown,
                                onPressed: busy || index == values.length - 1
                                    ? null
                                    : () => _move(values, index, index + 1),
                                icon: const SaIcon(
                                  icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowDown01),
                                ),
                              ),
                              SaIconButton(
                                tooltip: t.common.edit,
                                onPressed: busy ? null : () => _edit(bookmark),
                                icon: const SaIcon(
                                  icon: SaIconSource.huge(HugeIconsStrokeRounded.edit03),
                                ),
                              ),
                              if (bookmark.builtinKey == null)
                                SaIconButton(
                                  tooltip: t.common.delete,
                                  icon: const SaIcon(
                                    icon: SaIconSource.huge(HugeIconsStrokeRounded.trash),
                                  ),
                                  onPressed: busy
                                      ? null
                                      : () {
                                          final owner = _owner;
                                          unawaited(
                                            showSaAdaptiveSurface<void>(
                                              context: context,
                                              barrierLabel: t.common.close,
                                              builder: (_) => BlocProvider.value(
                                                value: owner,
                                                child: _DeleteBookmark(
                                                  bookmark: bookmark,
                                                  destinations: values
                                                      .where((b) => b.id != bookmark.id)
                                                      .toList(),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _DeleteBookmark extends StatefulWidget {
  const _DeleteBookmark({
    required this.bookmark,
    required this.destinations,
  });

  final LibraryBookmark bookmark;
  final List<LibraryBookmark> destinations;

  @override
  State<_DeleteBookmark> createState() => _DeleteBookmarkState();
}

class _DeleteBookmarkState extends State<_DeleteBookmark> {
  late String _destination = widget.destinations.firstOrNull?.id ?? '';
  final _session = Object();

  void _delete() => unawaited(
    context.read<BookmarkManagerCubit>().remove(
      _session,
      widget.bookmark.id,
      _destination.isEmpty ? null : _destination,
    ),
  );

  @override
  Widget build(BuildContext context) => BlocConsumer<BookmarkManagerCubit, BookmarkManagerState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      final mutation = state.mutation;
      if (!identical(mutation.session, _session)) return;
      if (mutation is BookmarkMutation$Success) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      } else if (mutation is BookmarkMutation$Failure) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: Translations.of(context).library.errors.delete,
        );
      }
    },
    builder: (context, state) {
      final saving = state.mutation is BookmarkMutation$Pending;
      final t = Translations.of(context);
      return SaAdaptiveSurface(
        title: t.library.manager.deleteTitle,
        closeLabel: t.common.close,
        content: Column(
          spacing: AppSpacing.m,
          children: [
            SaText(widget.bookmark.i18n(t), style: AppTextStyle.titleM),
            SaText(t.library.manager.deleteDescription, style: AppTextStyle.body),
            SaDropdown<String>(
              value: _destination,
              labelText: t.library.manager.destination,
              items: [
                SaDropdownItem(value: '', label: SaText(t.common.none)),
                for (final bookmark in widget.destinations)
                  SaDropdownItem(value: bookmark.id, label: SaText(bookmark.i18n(t))),
              ],
              onChanged: saving
                  ? null
                  : (value) {
                      if (value != null) setState(() => _destination = value);
                    },
            ),
          ],
        ),
        actions: [
          SaTextButton(
            onPressed: saving ? null : () => context.router.pop(),
            child: SaText(t.common.cancel),
          ),
          SaTextButton(onPressed: saving ? null : _delete, child: SaText(t.common.delete)),
        ],
      );
    },
  );
}
