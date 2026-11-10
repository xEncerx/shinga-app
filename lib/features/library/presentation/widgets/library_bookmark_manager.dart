import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/features/library/presentation/widgets/widgets.dart';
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
  late Stream<List<LibraryBookmark>> _bookmarks = _watchBookmarks();
  List<LibraryBookmark>? _pendingOrder;
  bool _busy = false;
  int _generation = 0;

  @override
  void didUpdateWidget(LibraryBookmarkManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.library, widget.library)) {
      _generation++;
      _pendingOrder = null;
      _busy = false;
      _bookmarks = _watchBookmarks();
    }
  }

  Stream<List<LibraryBookmark>> _watchBookmarks() => widget.library.bookmarks.watch().map((values) {
    final pending = _pendingOrder;
    if (pending != null &&
        pending.length == values.length &&
        Iterable<int>.generate(values.length)
            .every((index) => pending[index].id == values[index].id)) {
      _pendingOrder = null;
    }
    return values;
  });

  Future<void> _reorder(List<LibraryBookmark> values) async {
    if (!mounted || _busy) return;
    final generation = _generation;
    final library = widget.library;
    setState(() {
      _pendingOrder = values;
      _busy = true;
    });
    try {
      await library.bookmarks.reorder(values.map((bookmark) => bookmark.id).toList());
    } on Object catch (error, stackTrace) {
      if (error is! AppFailure) {
        FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stackTrace));
      }
      if (mounted && generation == _generation) {
        final t = Translations.of(context);
        setState(() => _pendingOrder = null);
        ScaffoldMessengerHelper.showError(
          context: context,
          title: t.library.errors.saveBookmark,
          actionLabel: t.common.retry,
          onAction: () => _reorder(values),
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _edit(List<LibraryBookmark> values, [LibraryBookmark? bookmark]) =>
      showSaAdaptiveSurface<void>(
        context: context,
        barrierLabel: Translations.of(context).common.close,
        builder: (_) => LibraryBookmarkEditor(
          library: widget.library,
          bookmark: bookmark,
          order: values.isEmpty
              ? 0
              : values.map((b) => b.order).reduce((a, b) => a > b ? a : b) + 1,
        ),
      );

  void _move(List<LibraryBookmark> values, int from, int to) {
    if (_busy || to < 0 || to >= values.length || from == to) return;
    final reordered = values.toList();
    reordered.insert(to, reordered.removeAt(from));
    unawaited(_reorder(reordered));
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return StreamBuilder<List<LibraryBookmark>>(
      stream: _bookmarks,
      builder: (_, snapshot) {
        final ready =
            snapshot.connectionState == ConnectionState.active &&
            snapshot.hasData &&
            !snapshot.hasError;
        final values = _pendingOrder ?? snapshot.data ?? const <LibraryBookmark>[];
        return SaAdaptiveSurface(
          title: t.library.manager.title,
          closeLabel: t.common.close,
          actions: [
            SaTextButton(
              onPressed: _busy || !ready ? null : () => _edit(values),
              child: SaText(t.common.add),
            ),
          ],
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.s,
            children: [
              if (snapshot.hasError)
                Center(
                  child: SaStateMessage.error(
                    title: t.library.errors.load,
                    buttonText: t.common.retry,
                    onPressed: () => setState(() {
                      _pendingOrder = null;
                      _bookmarks = _watchBookmarks();
                    }),
                    compact: true,
                  ),
                )
              else if (!ready)
                const Center(child: CircularProgressIndicator())
              else if (values.isEmpty)
                SaStateMessage.empty(title: t.common.none),
              if (ready)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: values.length,
                  onReorderItem: (from, to) => _move(values, from, to),
                  itemBuilder: (context, index) {
                    final bookmark = values[index];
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
                              Expanded(child: SaText(bookmark.i18n(t), style: AppTextStyle.titleM)),
                              Tooltip(
                                message: t.library.manager.reorder,
                                child: ReorderableDragStartListener(
                                  enabled: !_busy,
                                  index: index,
                                  child: const Padding(
                                    padding: EdgeInsets.all(AppSpacing.m),
                                    child: SaIcon(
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
                                tooltip: t.common.moveUp,
                                onPressed: _busy || index == 0
                                    ? null
                                    : () => _move(values, index, index - 1),
                                icon: const SaIcon(
                                  icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowUp01),
                                ),
                              ),
                              SaIconButton(
                                tooltip: t.common.moveDown,
                                onPressed: _busy || index == values.length - 1
                                    ? null
                                    : () => _move(values, index, index + 1),
                                icon: const SaIcon(
                                  icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowDown01),
                                ),
                              ),
                              SaIconButton(
                                tooltip: t.common.edit,
                                onPressed: _busy ? null : () => _edit(values, bookmark),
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
                                  onPressed: _busy
                                      ? null
                                      : () => showSaAdaptiveSurface<void>(
                                          context: context,
                                          barrierLabel: t.common.close,
                                          builder: (_) => _DeleteBookmark(
                                            library: widget.library,
                                            bookmark: bookmark,
                                            destinations: values
                                                .where((b) => b.id != bookmark.id)
                                                .toList(),
                                          ),
                                        ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class _DeleteBookmark extends StatefulWidget {
  const _DeleteBookmark({
    required this.library,
    required this.bookmark,
    required this.destinations,
  });

  final LibraryApplication library;
  final LibraryBookmark bookmark;
  final List<LibraryBookmark> destinations;

  @override
  State<_DeleteBookmark> createState() => _DeleteBookmarkState();
}

class _DeleteBookmarkState extends State<_DeleteBookmark> {
  late String _destination = widget.destinations.firstOrNull?.id ?? '';
  bool _saving = false;

  Future<void> _delete() async {
    setState(() => _saving = true);
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    try {
      await widget.library.bookmarks.remove(
        widget.bookmark.id,
        reassignTo: _destination.isEmpty ? null : _destination,
      );
      if (mounted && route != null && route.isActive) navigator.removeRoute(route);
    } on Object catch (error, stackTrace) {
      if (error is! AppFailure) {
        FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stackTrace));
      }
      if (mounted) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: Translations.of(context).library.errors.delete,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _destination = value);
                  },
          ),
        ],
      ),
      actions: [
        SaTextButton(
          onPressed: _saving ? null : () => context.router.pop(),
          child: SaText(t.common.cancel),
        ),
        SaTextButton(onPressed: _saving ? null : _delete, child: SaText(t.common.delete)),
      ],
    );
  }
}
