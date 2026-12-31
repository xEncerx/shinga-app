import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_edit_dialog.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_rating_section.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_read_button.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_user_rating_display.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps checkpoint updates independent of title metadata and cover rendering.
class TitleDetailReadingSection extends StatelessWidget {
  /// Creates the reading region for a resolved title name.
  const TitleDetailReadingSection({required this.title, super.key});

  /// Resolved search title.
  final String title;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<TitleDetailCubit, TitleDetailState, (EntryTarget, Progress)?>(
        selector: (state) {
          final entry = state.data?.entry;
          return entry == null ? null : (entry.target, entry.userState.progress);
        },
        builder: (context, saved) => TitleDetailReadButton(title: title, saved: saved),
      );
}

/// Displays the independently changing personal rating.
class TitleDetailPersonalRating extends StatelessWidget {
  /// Chooses the wide editor or narrow read-only row.
  const TitleDetailPersonalRating({super.key});

  @override
  Widget build(BuildContext context) => BlocSelector<TitleDetailCubit, TitleDetailState, int?>(
    selector: (state) => state.displayedRating,
    builder: (context, rating) => context.isTabletOrLarger
        ? TitleDetailRatingButton(rating: rating)
        : rating == null
        ? const SizedBox.shrink()
        : TitleDetailUserRatingDisplay(rating: rating),
  );
}

/// Displays the full saved Markdown note in the page's own scroll.
class TitleDetailNoteSection extends StatelessWidget {
  /// Creates an independently observed note region.
  const TitleDetailNoteSection({super.key});

  Future<void> _edit(BuildContext context) async {
    final cubit = context.read<TitleDetailCubit>();
    final entry = cubit.state.data?.entry;
    if (entry == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: TitleDetailEditDialog.note(
          note: entry.userState.note,
          target: entry.target,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      BlocSelector<TitleDetailCubit, TitleDetailState, (String?, String)>(
        selector: (state) => (state.data?.entry?.id, state.data?.entry?.userState.note ?? ''),
        builder: (context, value) {
          if (value.$1 == null) return const SizedBox.shrink();
          final t = Translations.of(context);
          if (value.$2.isEmpty) {
            return SaButton.text(
              onPressed: () => _edit(context),
              label: SaText(t.titleDetail.note.add),
              icon: AppIcons.edit,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.s8,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: SaText(t.titleDetail.note.title, style: AppTextStyle.titleMedium),
                  ),
                  SaIconButton.standard(
                    icon: AppIcons.edit,
                    tooltip: t.titleDetail.noteDialog.title,
                    onPressed: () => _edit(context),
                  ),
                ],
              ),
              SaMarkdown(text: value.$2),
            ],
          );
        },
      );
}
