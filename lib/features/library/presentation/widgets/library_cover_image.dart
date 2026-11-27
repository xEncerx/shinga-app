import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/initialization/model/inherited_dependencies.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/titles/presentation/widgets/title_cover.dart';
import 'package:ui_kit/ui_kit.dart';

/// Renders effective saved covers without acquiring or subscribing to a provider.
class LibraryCoverImage extends StatefulWidget {
  /// Creates a cover with shared image, loading, and error geometry.
  const LibraryCoverImage({
    required this.cover,
    this.width,
    this.height,
    this.decodeWidth,
    this.aspectRatio = 2 / 3,
    this.borderRadius,
    this.opacity,
    this.fit = BoxFit.cover,
    this.thumbnailFirst = false,
    this.useCache = true,
    super.key,
  });

  /// The effective cover; null displays the fallback image.
  final LibraryCover? cover;

  /// The maximum cover width.
  final double? width;

  /// The maximum cover height.
  final double? height;

  /// Stable logical decode width; null uses TitleCover's preview resolution.
  final int? decodeWidth;

  /// The width-to-height ratio; null fills the available constraints.
  final double? aspectRatio;

  /// The corner radius; defaults to the standard card radius.
  final BorderRadius? borderRadius;

  /// The opacity applied to images and placeholders.
  final double? opacity;

  /// How the image fills its bounds.
  final BoxFit fit;

  /// Previews prefer thumbnails; detail callers retain original-first rendering.
  final bool thumbnailFirst;

  /// Caches remote bytes on disk for saved titles; source-only callers disable it.
  final bool useCache;

  @override
  State<LibraryCoverImage> createState() => _LibraryCoverImageState();
}

class _LibraryCoverImageState extends State<LibraryCoverImage> {
  Future<SaImageSource>? _asset;
  String? _assetId;
  LibraryAssets? _assets;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveAsset();
  }

  @override
  void didUpdateWidget(LibraryCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveAsset();
  }

  void _resolveAsset() {
    if (widget.cover case AssetLibraryCover(:final assetId)) {
      final assets = context.deps.library.assets;
      if (_assetId == assetId && identical(_assets, assets)) return;
      _assetId = assetId;
      _assets = assets;
      _asset = assets.resolve(assetId).then((file) => SaImageSource.provider(FileImage(file)));
    } else {
      _assetId = null;
      _assets = null;
      _asset = null;
    }
  }

  TitleCover _cover({SaImageSource? image, bool loading = false}) {
    if (loading) {
      return TitleCover.loading(
        width: widget.width,
        height: widget.height,
        aspectRatio: widget.aspectRatio,
        borderRadius: widget.borderRadius,
        opacity: widget.opacity,
        fit: widget.fit,
      );
    }
    if (image == null) {
      return TitleCover.error(
        width: widget.width,
        height: widget.height,
        aspectRatio: widget.aspectRatio,
        borderRadius: widget.borderRadius,
        opacity: widget.opacity,
        fit: widget.fit,
      );
    }
    return TitleCover(
      cover: image,
      decodeWidth: widget.decodeWidth,
      width: widget.width,
      height: widget.height,
      aspectRatio: widget.aspectRatio,
      borderRadius: widget.borderRadius,
      opacity: widget.opacity,
      fit: widget.fit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final remote = switch (widget.cover) {
      SourceLibraryCover(:final cover) =>
        widget.thumbnailFirst
            ? cover.thumbnailUrl ?? cover.originalUrl
            : cover.originalUrl ?? cover.thumbnailUrl,
      UrlLibraryCover(:final url) => url,
      AssetLibraryCover() || null => null,
    };
    if (remote != null) {
      return _cover(image: SaImageSource.network(remote, useCache: widget.useCache));
    }
    if (widget.cover is! AssetLibraryCover) return _cover();
    return FutureBuilder<SaImageSource>(
      key: ValueKey(_assetId),
      future: _asset,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return _cover(loading: true);
        return _cover(image: snapshot.hasError ? null : snapshot.data);
      },
    );
  }
}
