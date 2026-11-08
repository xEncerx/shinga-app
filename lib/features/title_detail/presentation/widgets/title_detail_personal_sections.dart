import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/title_detail/presentation/bloc/title_detail_cubit.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_edit_dialog.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_rating_section.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_read_button.dart';
import 'package:shinga/features/title_detail/presentation/widgets/title_detail_user_rating_display.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps checkpoint updates independent of title metadata and cover rendering.
class TitleDetailReadingSection extends StatelessWidget {
  /// Creates the reading region for a resolved title name.
  const TitleDetailReadingSection({required this.title, super.key});

  /// Resolved search title.
  final String title;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<TitleDetailCubit, TitleDetailState, (String?, String?, String, String)>(
        selector: (state) {
          final entry = state.data?.entry;
          return (
            entry?.id,
            entry?.userState.readUrl,
            entry?.userState.chapter ?? '',
            entry?.userState.volume ?? '',
          );
        },
        builder: (context, values) {
          final cubit = context.read<TitleDetailCubit>();
          return TitleDetailReadButton(
            key: ValueKey(values.$1),
            resolveReadUrl: () => cubit.resolveReadUrl(title),
            savedUrl: values.$2,
            chapter: values.$3,
            volume: values.$4,
            onUrlChanged: values.$1 == null ? null : (value) => cubit.readUrl(values.$1!, value),
            onCheckpointSave: values.$1 == null
                ? null
                : (chapter, volume) => cubit.checkpoint(values.$1!, chapter, volume),
          );
        },
      );
}

/// Displays the independently changing personal rating.
class TitleDetailPersonalRating extends StatelessWidget {
  /// Chooses the wide editor or narrow read-only row.
  const TitleDetailPersonalRating({this.wide = false, this.rating, this.scoredBy, super.key});

  /// Whether to show the wide rating editor.
  final bool wide;

  /// Source score.
  final double? rating;

  /// Source score count.
  final int? scoredBy;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<TitleDetailCubit, TitleDetailState, (bool, int?)>(
        selector: (state) => (state.data?.entry != null, state.displayedRating),
        builder: (context, value) => wide
            ? TitleDetailRatingSection(
                rating: rating,
                scoredBy: scoredBy,
                userRating: value.$2,
                onRatingChanged: value.$1 ? context.read<TitleDetailCubit>().rate : null,
              )
            : value.$2 == null
            ? const SizedBox.shrink()
            : TitleDetailUserRatingDisplay(rating: value.$2),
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
      builder: (_) => TitleDetailEditDialog(
        kind: TitleDetailEditKind.note,
        value: entry.userState.note,
        onSave: (value, _) => cubit.note(entry.id, value),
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
            return SaTextButton.icon(
              onPressed: () => _edit(context),
              label: SaText(t.titleDetail.note.add),
              icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.edit04)),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.s,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SaIconText(
                    icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.note04)),
                    label: SaText(t.titleDetail.note.title, style: AppTextStyle.title),
                  ),
                  SaIconButton(
                    icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.edit04)),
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
