import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/features.dart';
import 'package:ui_kit/ui_kit.dart';

/// A widget that displays the title's cover image in the detail page.
class TitleDetailPreviewCover extends StatelessWidget {
  /// Creates a [TitleDetailPreviewCover] instance.
  const TitleDetailPreviewCover({
    this.height = 220,
    this.showBookmark = true,
    super.key,
  });

  /// The height of the cover image.
  final double height;

  /// Whether to show the bookmark highlight.
  final bool showBookmark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: Stack(
          children: [
            // final bookmarkColor = bookmark?.highlightColor(context.appColors);
            // final hasEffectiveBookmark = bookmark != null && bookmarkColor != null;
            if (showBookmark) // && hasEffectiveBookmark
              _buildBookmarkHighlight(
                context,
                Colors.green,
              ), // Instead Colors.green - bookmarkColor
            Column(
              children: [
                const Flexible(
                  flex: 7,
                  child: TitleCover(coverUrl: 'Title Cover'),
                ),
                if (showBookmark) // && hasEffectiveBookmark
                  Flexible(
                    child: Center(
                      child: SaText(
                        'Bookmark name',
                        style: AppTextStyle.titleM.copyWith(
                          color: Colors.green.foreground(context),
                        ),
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

  /// Builds the gradient bookmark highlight shown at the bottom of the card.
  Widget _buildBookmarkHighlight(BuildContext context, Color highlightColor) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: SizedBox(
          height: height / 1.5,
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(AppRadius.card),
                bottomRight: Radius.circular(AppRadius.card),
              ),
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  highlightColor.withValues(alpha: 1),
                  highlightColor.withValues(alpha: 0.8),
                  highlightColor.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
