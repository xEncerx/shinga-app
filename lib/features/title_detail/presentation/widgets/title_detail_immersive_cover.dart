import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/library.dart';

/// A widget that displays an immersive cover image for a title.
class TitleDetailImmersiveCover extends StatelessWidget {
  /// Creates a [TitleDetailImmersiveCover] widget.
  const TitleDetailImmersiveCover({
    required this.cover,
    required this.entryId,
    required this.useCache,
    super.key,
  });

  /// The effective cover used as the page background.
  final LibraryCover? cover;

  /// Owner of saved artwork.
  final String? entryId;

  /// Whether this saved title's remote cover may be cached on disk.
  final bool useCache;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          LibraryCoverImage(
            cover: cover,
            entryId: entryId,
            useCache: useCache,
            decodeWidth: 1024,
            aspectRatio: null,
            borderRadius: BorderRadius.zero,
            opacity: 0.2,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                stops: const [0, 0.5],
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [bg, bg.withValues(alpha: 0)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
