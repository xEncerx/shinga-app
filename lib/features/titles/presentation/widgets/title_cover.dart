import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays a cover, a loading shimmer, or the fallback image.
class TitleCover extends StatelessWidget {
  /// Displays an image with loading and error placeholders.
  const TitleCover({
    required SaImageSource this.cover,
    super.key,
    this.width,
    this.height,
    this.decodeWidth,
    this.aspectRatio = 2 / 3,
    this.borderRadius,
    this.opacity,
    this.fit = BoxFit.cover,
  }) : _state = _CoverState.image;

  /// Displays a shimmer before an image source is available.
  const TitleCover.loading({
    super.key,
    this.width,
    this.height,
    this.decodeWidth,
    this.aspectRatio = 2 / 3,
    this.borderRadius,
    this.opacity,
    this.fit = BoxFit.cover,
  }) : cover = null,
       _state = _CoverState.loading;

  /// Displays the fallback image when a cover is unavailable.
  const TitleCover.error({
    super.key,
    this.width,
    this.height,
    this.decodeWidth,
    this.aspectRatio = 2 / 3,
    this.borderRadius,
    this.opacity,
    this.fit = BoxFit.cover,
  }) : cover = null,
       _state = _CoverState.error;

  /// Displays a remote cover with optional caching.
  TitleCover.fromUrl({
    required Uri coverUrl,
    super.key,
    this.width,
    this.height,
    this.decodeWidth,
    this.aspectRatio = 2 / 3,
    this.borderRadius,
    this.opacity,
    this.fit = BoxFit.cover,
    bool useCache = false,
  }) : cover = SaImageSource.network(coverUrl, useCache: useCache),
       _state = _CoverState.image;

  /// The image source, absent in explicit loading and error states.
  final SaImageSource? cover;

  /// The maximum cover width.
  final double? width;

  /// The maximum cover height.
  final double? height;

  /// Stable decode width in logical pixels; null uses the 192-pixel preview size.
  ///
  /// Detail and background callers supply their own size, independent of resize.
  final int? decodeWidth;

  /// The width-to-height ratio; null fills the available constraints.
  final double? aspectRatio;

  /// The corner radius; defaults to the standard card radius.
  final BorderRadius? borderRadius;

  /// The opacity applied to images and placeholders.
  final double? opacity;

  /// How the image fills its bounds.
  final BoxFit fit;

  final _CoverState _state;

  Widget _fallback() => SaImage(
    image: const SaImageSource.asset('assets/images/404_placeholder.png'),
    fit: fit,
  );

  @override
  Widget build(BuildContext context) {
    var content = switch (_state) {
      _CoverState.loading => const SaShimmer(),
      _CoverState.error => _fallback(),
      _CoverState.image => SaImage(
        image: cover!,
        cacheWidth: ((decodeWidth ?? 192) * MediaQuery.devicePixelRatioOf(context)).ceil(),
        fit: fit,
        placeholder: (_) => const SaShimmer(),
        errorWidget: (_, _, _) => _fallback(),
      ),
    };
    if (opacity != null) content = Opacity(opacity: opacity!, child: content);
    content = ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.circular(AppRadius.card),
      child: content,
    );
    if (aspectRatio != null) {
      content = AspectRatio(aspectRatio: aspectRatio!, child: content);
    }
    if (width != null || height != null) {
      content = ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width ?? double.infinity,
          maxHeight: height ?? double.infinity,
        ),
        child: content,
      );
    }
    return content;
  }
}

enum _CoverState { image, loading, error }
