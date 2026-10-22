import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/features.dart';
import 'package:ui_kit/ui_kit.dart';

/// Page that displays detailed information about a title.
@RoutePage()
class TitleDetailPage extends StatelessWidget {
  /// Creates a [TitleDetailPage] widget.
  const TitleDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    return context.isTabletOrLarger
        ? const TitleDetailWideLayout()
        : const TitleDetailNarrowLayout();
  }
}
