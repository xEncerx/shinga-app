import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:octo_image/octo_image.dart';

/// An asset, network, or caller-owned provider image source.
sealed class SaImageSource {
  /// Creates a [SaImageSource] instance.
  const SaImageSource();

  /// Creates an asset image source from [assetName].
  const factory SaImageSource.asset(String assetName) = _SaAssetImage;

  /// Creates a network source; [useCache] enables disk caching, not memory caching.
  const factory SaImageSource.network(Uri url, {bool useCache}) = _SaNetworkImage;

  /// Uses a caller-owned provider, including MemoryImage and FileImage.
  const factory SaImageSource.provider(ImageProvider<Object> provider) = _SaProviderImage;
}

/// Asset image source implementation.
final class _SaAssetImage extends SaImageSource {
  /// Creates a [_SaAssetImage] instance.
  const _SaAssetImage(this.assetName);

  /// The asset path.
  final String assetName;
}

/// Network image source implementation.
final class _SaNetworkImage extends SaImageSource {
  /// Creates a [_SaNetworkImage] instance.
  const _SaNetworkImage(this.url, {this.useCache = true});

  /// The network URL.
  final Uri url;

  /// Whether to cache downloaded bytes on disk in addition to Flutter's image cache.
  final bool useCache;
}

/// Caller-owned provider image source implementation.
final class _SaProviderImage extends SaImageSource {
  /// Creates a [_SaProviderImage] instance.
  const _SaProviderImage(this.provider);

  /// The image provider.
  final ImageProvider<Object> provider;
}

/// A versatile image widget supporting assets, network images, and providers.
///
/// Provides caching, loading placeholders, and error handling.
class SaImage extends StatefulWidget {
  /// Creates a [SaImage] widget.
  const SaImage({
    required this.image,
    super.key,
    this.width,
    this.height,
    this.cacheWidth,
    this.borderRadius,
    this.aspectRatio,
    this.scale = 1.0,
    this.opacity,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.medium,
    this.placeholder,
    this.errorWidget,
    this.semanticLabel,
    this.excludeFromSemantics = false,
  }) : assert(cacheWidth == null || cacheWidth > 0, 'cacheWidth must be positive.');

  /// The source of the image to display.
  final SaImageSource image;

  /// The width of the image.
  final double? width;

  /// The height of the image.
  final double? height;

  /// Decode width in physical pixels; null retains the provider's resolution.
  ///
  /// Height follows the original aspect ratio. Existing ResizeImage providers
  /// retain their own decode policy.
  final int? cacheWidth;

  /// The border radius for rounding the corners of the image.
  final BorderRadius? borderRadius;

  /// The aspect ratio to maintain.
  final double? aspectRatio;

  /// Asset/network resolution scale; a supplied provider owns its own scale.
  final double scale;

  /// How the image should be inscribed into the space.
  final BoxFit fit;

  /// The opacity of the image, between 0.0 (fully transparent) and 1.0 (fully opaque).
  final double? opacity;

  /// The quality of the image filtering.
  final FilterQuality filterQuality;

  /// Custom placeholder widget builder.
  final Widget Function(BuildContext ctx)? placeholder;

  /// Custom error widget builder.
  final Widget Function(BuildContext ctx, Object error, StackTrace? stackTrace)? errorWidget;

  /// Accessible description of the image; null leaves an unlabeled semantics node.
  final String? semanticLabel;

  /// Whether the image is decorative and should be hidden from accessibility.
  final bool excludeFromSemantics;

  @override
  State<SaImage> createState() => _SaImageState();
}

class _SaImageState extends State<SaImage> {
  late DisposableBuildContext<State<SaImage>> _scrollAwareContext;

  @override
  void initState() {
    super.initState();
    _scrollAwareContext = DisposableBuildContext<State<SaImage>>(this);
  }

  @override
  void dispose() {
    _scrollAwareContext.dispose();
    super.dispose();
  }

  ImageProvider<Object> _providerFor(SaImageSource source) => switch (source) {
    _SaAssetImage(:final assetName) => ExactAssetImage(assetName, scale: widget.scale),
    _SaNetworkImage(:final url, :final useCache) =>
      useCache
          ? CachedNetworkImageProvider(url.toString(), scale: widget.scale)
          : NetworkImage(url.toString(), scale: widget.scale),
    _SaProviderImage(:final provider) => provider,
  };

  @override
  Widget build(BuildContext context) {
    final sourceProvider = _providerFor(widget.image);
    final provider = widget.image is _SaAssetImage || sourceProvider is ResizeImage
        ? sourceProvider
        : ResizeImage.resizeIfNeeded(widget.cacheWidth, null, sourceProvider);
    Widget imageWidget = OctoImage(
      key: ValueKey(provider),
      image: ScrollAwareImageProvider(
        context: _scrollAwareContext,
        imageProvider: provider,
      ),
      fit: widget.fit,
      filterQuality: widget.filterQuality,
      placeholderBuilder: widget.placeholder,
      errorBuilder: widget.errorWidget,
    );
    if (widget.opacity != null) {
      imageWidget = Opacity(opacity: widget.opacity!, child: imageWidget);
    }

    // Apply border radius if specified
    if (widget.borderRadius != null) {
      imageWidget = ClipRRect(
        borderRadius: widget.borderRadius!,
        child: imageWidget,
      );
    }

    // Wrap with AspectRatio if aspectRatio is specified
    if (widget.aspectRatio != null) {
      imageWidget = AspectRatio(
        aspectRatio: widget.aspectRatio!,
        child: imageWidget,
      );
    }

    // Wrap with SizedBox if width or height is specified
    if (widget.width != null || widget.height != null) {
      imageWidget = ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.width ?? double.infinity,
          maxHeight: widget.height ?? double.infinity,
        ),
        child: imageWidget,
      );
    }

    return Semantics(
      image: !widget.excludeFromSemantics,
      label: widget.excludeFromSemantics ? null : widget.semanticLabel,
      excludeSemantics: true,
      child: imageWidget,
    );
  }
}
