import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/presentation/widgets/catalog_titles.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';
import 'package:shinga/features/titles/titles.dart';

/// Repeats the global home's bounded selection in both scroll directions.
class HomeTitleCarousel extends StatelessWidget {
  /// Keeps source homes and other catalog carousels finite.
  const HomeTitleCarousel({required this.items, super.key});

  /// Unique selected titles; repeated cards are built only near the viewport.
  final List<CatalogTitlePreview> items;

  static const ValueKey<String> _center = ValueKey('home-carousel-center');

  @override
  Widget build(BuildContext context) {
    final looping = items.length > 1;
    return SizedBox(
      height: TitleCard.defaultHeight,
      child: CustomScrollView(
        scrollDirection: Axis.horizontal,
        center: _center,
        slivers: [
          // The preceding sliver grows towards negative scroll offsets.
          SliverFixedExtentList(
            itemExtent: TitleCard.defaultWidth,
            delegate: SliverChildBuilderDelegate(
              (context, index) => CatalogTitleButton(
                item: items[(-index - 1) % items.length],
                onActivate: (item) => context.router.push(
                  TitleDetailRoute(target: TitleDetailTarget.source(item.reference)),
                ),
              ),
              childCount: looping ? null : 0,
              addSemanticIndexes: false,
            ),
          ),
          SliverFixedExtentList(
            key: _center,
            itemExtent: TitleCard.defaultWidth,
            delegate: SliverChildBuilderDelegate(
              (context, index) => CatalogTitleButton(
                item: items[index % items.length],
                onActivate: (item) => context.router.push(
                  TitleDetailRoute(target: TitleDetailTarget.source(item.reference)),
                ),
              ),
              childCount: looping ? null : items.length,
              addSemanticIndexes: false,
            ),
          ),
        ],
      ),
    );
  }
}
