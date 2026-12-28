import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/application/library_application.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Resolves saved bookmark presentation once for a bounded catalog dataset.
class CatalogTitles extends StatefulWidget {
  /// Shares one membership/dictionary subscription across every title child.
  ///
  /// The application scope owns the borrowed library for this widget's
  /// lifetime. Changing [items] replaces the bounded membership watch.
  const CatalogTitles({required this.items, required this.child, super.key});

  /// Current catalog results, never the complete local library.
  final List<CatalogTitlePreview> items;

  /// Lazy result presentation.
  final Widget child;

  @override
  State<CatalogTitles> createState() => _CatalogTitlesState();
}

class _CatalogTitlesState extends State<CatalogTitles> {
  Set<SourceKey> _keys = {};
  Map<SourceKey, Membership> _refs = {};

  // Cancelled in _close().
  // ignore: cancel_subscriptions
  StreamSubscription<Map<SourceKey, Membership>>? _memberships;

  int _generation = 0;
  LibraryApplication? _library;

  void _report(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'library catalog overlay',
      ),
    );
  }

  void _cancel(StreamSubscription<Object?>? subscription) {
    if (subscription != null) {
      unawaited(subscription.cancel().catchError(_report));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final library = context.deps.library;
    if (!identical(_library, library)) {
      _library = library;
      _generation++;
      _cancel(_memberships);

      _memberships = null;
      _keys = {};
      _refs = {};
    }
    _watch();
  }

  @override
  void didUpdateWidget(CatalogTitles oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watch();
  }

  void _watch() {
    final keys = widget.items
        .map((item) => SourceKey(item.reference.source.pluginId, item.reference.titleId))
        .toSet();
    if (setEquals(keys, _keys)) return;
    _keys = keys;
    final generation = ++_generation;
    _cancel(_memberships);
    _refs = {};
    _memberships = _library!.store.watchMemberships(keys).listen((refs) {
      if (mounted && generation == _generation) setState(() => _refs = refs);
    }, onError: _report);
  }

  @override
  void dispose() {
    _generation++;
    _cancel(_memberships);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _CatalogBookmarks(
    bookmarks: _refs,
    child: widget.child,
  );
}

class _CatalogBookmarks extends InheritedWidget {
  const _CatalogBookmarks({required this.bookmarks, required super.child});

  final Map<SourceKey, Membership> bookmarks;

  @override
  bool updateShouldNotify(_CatalogBookmarks oldWidget) =>
      !mapEquals(bookmarks, oldWidget.bookmarks);
}

/// One catalog item using the shared bounded overlay and pure title primitives.
class CatalogTitleButton extends StatelessWidget {
  /// Uses card presentation unless a local result or wide group requests a tile.
  const CatalogTitleButton({
    required this.item,
    required this.onActivate,
    this.tile = false,
    super.key,
  });

  /// Real provider preview; no detail acquisition is performed here.
  final CatalogTitlePreview item;

  /// Selects the pure horizontal presentation.
  final bool tile;

  /// Activates this title in the owning presentation flow.
  final void Function(CatalogTitlePreview) onActivate;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final membership = context
        .dependOnInheritedWidgetOfExactType<_CatalogBookmarks>()
        ?.bookmarks[SourceKey(item.reference.source.pluginId, item.reference.titleId)];
    final bookmark = membership is Membership$Unique ? membership.bookmark : null;
    final url = item.cover?.thumbnailUrl ?? item.cover?.originalUrl;
    final cover = url == null
        ? const SaImageSource.asset('assets/images/404_placeholder.png')
        : SaImageSource.network(url, useCache: false);

    final button = tile
        ? TitleTile(
            previewCover: cover,
            previewName: item.title.resolveLocale(t),
            onTap: () => onActivate(item),
            bookmarkName: bookmark?.i18n(t),
            bookmarkIcon: bookmark?.icon,
            bookmarkColor: bookmark == null ? null : Color(bookmark.argb),
          )
        : TitleCard(
            previewCover: cover,
            previewName: item.title.resolveLocale(t),
            onTap: () => onActivate(item),
            bookmarkColor: bookmark == null ? null : Color(bookmark.argb),
          );
    if (membership is! Membership$Ambiguous) return button;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        button,
        PositionedDirectional(
          top: AppSpacing.xs,
          end: AppSpacing.xs,
          child: Tooltip(
            message: t.titleDetail.ambiguous,
            child: const SaIcon(icon: SaIconSource.material(Icons.warning_rounded)),
          ),
        ),
      ],
    );
  }
}

/// Lazy horizontal cards shared by homes and global source search groups.
class CatalogTitleCarousel extends StatelessWidget {
  /// Preserves provider order unless the owning state supplied a random selection.
  const CatalogTitleCarousel({required this.items, required this.onActivate, super.key});

  /// Bounded current section items.
  final List<CatalogTitlePreview> items;

  /// Activates a selected title.
  final void Function(CatalogTitlePreview) onActivate;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: TitleCard.defaultHeight,
    child: ListView.builder(
      scrollDirection: Axis.horizontal,
      itemExtent: TitleCard.defaultWidth,
      itemCount: items.length,
      itemBuilder: (context, index) =>
          CatalogTitleButton(item: items[index], onActivate: onActivate),
    ),
  );
}
