import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/narrow_menu_overlay/title_detail_rating_slider.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Returns whether the page should open its shared bookmark dialog.
Future<bool> showTitleDetailMenuOverlay(BuildContext context) async {
  final cubit = context.read<TitleDetailCubit>();
  return await showGeneralDialog<bool>(
        context: context,
        barrierLabel: Translations.of(context).common.close,
        barrierDismissible: true,
        barrierColor: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.7),
        pageBuilder: (_, _, _) =>
            BlocProvider.value(value: cubit, child: const TitleDetailMenuOverlay()),
      ) ??
      false;
}

/// Displays immediate rating controls and a single bookmark action.
class TitleDetailMenuOverlay extends StatelessWidget {
  /// Creates controls bound to the page's live state.
  const TitleDetailMenuOverlay({super.key});

  void _close(BuildContext context) => context.router.pop(false);
  void _bookmark(BuildContext context) => context.router.pop(true);

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: Column(
        spacing: AppSpacing.s8,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SaButton.filled(
            onPressed: () => _bookmark(context),
            label: SaText(t.titleDetail.bookmarkDialog.title),
          ),
          Row(
            spacing: AppSpacing.s8,
            mainAxisSize: MainAxisSize.min,
            children: [
              BlocSelector<TitleDetailCubit, TitleDetailState, (bool, int?)>(
                selector: (state) => (state.data?.entry != null, state.displayedRating),
                builder: (context, value) => value.$1
                    ? TitleDetailRatingSlider(
                        rating: value.$2,
                        onRatingChanged: context.read<TitleDetailCubit>().rate,
                      )
                    : const SizedBox.shrink(),
              ),
              SaFloatingActionButton(
                tooltip: t.common.close,
                onPressed: () => _close(context),
                child: const SaIcon(icon: AppIcons.close),
              ),
            ],
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _close(context),
        child: const SizedBox.expand(),
      ),
    );
  }
}
