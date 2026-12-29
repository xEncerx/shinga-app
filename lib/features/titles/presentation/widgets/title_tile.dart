import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/titles/presentation/widgets/title_cover.dart';
import 'package:ui_kit/ui_kit.dart';

/// Pure horizontal title presentation with an optional real bookmark footer.
class TitleTile extends StatelessWidget {
  /// Requires actual catalog data and a meaningful navigation action.
  const TitleTile({
    required this.previewName,
    required this.onTap,
    this.previewCover,
    this.bookmarkName,
    this.bookmarkIcon,
    this.bookmarkColor,
    this.cover,
    super.key,
  }) : assert((previewCover == null) != (cover == null), 'Supply exactly one cover source.');

  /// Actual cover or application fallback.
  final SaImageSource? previewCover;

  /// Optional pure cover slot, independent of persistence and navigation.
  final Widget? cover;

  /// Localized source title.
  final String previewName;

  /// Opens the selected title.
  final VoidCallback onTap;

  /// Real saved bookmark label; null hides the entire footer.
  final String? bookmarkName;

  /// Persisted bookmark icon resolved by presentation.
  final SaIconSource? bookmarkIcon;

  /// Persisted bookmark highlight.
  final Color? bookmarkColor;

  /// Stable list geometry.
  static const double defaultHeight = 140;

  /// Readable maximum width.
  static const double maxWidth = 600;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: maxWidth),
    child: SizedBox(
      height: defaultHeight,
      child: Card(
        margin: const EdgeInsets.all(AppSpacing.s4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              SizedBox(
                width: 88,
                child: cover ?? TitleCover(cover: previewCover!, borderRadius: BorderRadius.zero),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.s12),
                        child: SaText(
                          previewName,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.titleSmall,
                        ),
                      ),
                    ),
                    if (bookmarkName != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s12,
                          vertical: AppSpacing.s8,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              (bookmarkColor ?? context.colors.primary).withValues(alpha: 0.3),
                              (bookmarkColor ?? context.colors.primary).withValues(alpha: 0.02),
                            ],
                          ),
                        ),
                        child: Row(
                          spacing: AppSpacing.s8,
                          children: [
                            if (bookmarkIcon != null)
                              SaIcon(icon: bookmarkIcon!, color: bookmarkColor),
                            Expanded(
                              child: SaText(
                                bookmarkName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
