import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/titles/presentation/widgets/title_cover.dart';
import 'package:ui_kit/ui_kit.dart';

/// A compact card widget that displays some information about a title.
class TitleCard extends StatelessWidget {
  /// Creates a [TitleCard] widget.
  const TitleCard({
    required this.previewName,
    required this.onTap,
    this.previewCover,
    this.bookmarkColor,
    this.cover,
    super.key,
  }) : assert((previewCover == null) != (cover == null), 'Supply exactly one cover source.');

  /// The cover image to display.
  final SaImageSource? previewCover;

  /// Optional pure cover slot for asynchronously resolved saved images.
  final Widget? cover;

  /// The title name in the current display language.
  final String previewName;

  /// The bookmark highlight color.
  final Color? bookmarkColor;

  /// Called when the card is tapped.
  final VoidCallback onTap;

  /// Fixed width for the card.
  static const double defaultWidth = 135;

  /// Fixed height for the card.
  static const double defaultHeight = 220;

  @override
  Widget build(BuildContext context) {
    const innerRadius = AppRadius.r16 - AppSpacing.s4;

    return SizedBox(
      width: defaultWidth,
      height: defaultHeight,
      child: Stack(
        children: [
          // ======== Bookmark highlight =========
          if (bookmarkColor != null) _BookmarkHighlight(color: bookmarkColor!),
          // ========= Main content card =========
          Card(
            margin: const EdgeInsets.all(AppSpacing.s4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(innerRadius),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s4).copyWith(top: AppSpacing.s8),
              child: Column(
                spacing: AppSpacing.s4,
                children: [
                  Flexible(
                    flex: 9,
                    child:
                        cover ??
                        TitleCover(
                          cover: previewCover!,
                          borderRadius: BorderRadius.circular(innerRadius - AppSpacing.s4),
                        ),
                  ),
                  Flexible(
                    flex: 2,
                    child: Center(
                      child: SaText(
                        previewName,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: AppTextStyle.bodyMedium.copyWith(
                          overflow: TextOverflow.ellipsis,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ========= Clickable area =========
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                mouseCursor: SystemMouseCursors.click,
                borderRadius: BorderRadius.circular(AppRadius.r16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookmarkHighlight extends StatelessWidget {
  const _BookmarkHighlight({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        width: double.infinity,
        height: TitleCard.defaultHeight / 1.5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(AppRadius.r16),
              bottomRight: Radius.circular(AppRadius.r16),
            ),
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                color.withValues(alpha: 0.8),
                color.withValues(alpha: 0.5),
                color.withValues(alpha: 0.2),
                color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
