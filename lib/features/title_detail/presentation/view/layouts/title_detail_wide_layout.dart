import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/features.dart';
import 'package:ui_kit/ui_kit.dart';

/// Layout widget for displaying title information on wide screens.
class TitleDetailWideLayout extends StatelessWidget {
  /// Creates a [TitleDetailWideLayout] widget.
  const TitleDetailWideLayout({super.key});

  @override
  Widget build(BuildContext context) {
    final leftColumnWidth = (MediaQuery.sizeOf(context).width / 3).clamp(200.0, 240.0);

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            const SizedBox(
              height: 300,
              child: TitleDetailImmersiveCover(),
            ),
            SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.m).copyWith(top: kToolbarHeight),
              child: Row(
                spacing: AppSpacing.m,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: leftColumnWidth,
                    child: const Column(
                      spacing: AppSpacing.m,
                      children: [
                        TitleCover(coverUrl: 'Some cover url'),
                        TitleDetailReadButton(),
                        TitleDetailBookmarkDropdown(),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      spacing: AppSpacing.m,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: SaText(
                                'Title name',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.h5,
                              ),
                            ),
                            const TitleDetailRatingSection(),
                          ],
                        ),
                        const TitleDetailWideInfoSection(),
                        const TitleDetailAltNames(),
                        const TitleDetailGenres(),
                        const TitleDetailCategories(),
                        const TitleDetailAuthors(),
                        const TitleDetailDescription(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Positioned(
              top: AppSpacing.s,
              left: AppSpacing.s,
              child: SaBackButton(),
            ),
          ],
        ),
      ),
    );
  }
}
