import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/presentation.dart';
import 'package:shinga/features/titles/titles.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays a source or saved title through the same responsive detail screen.
@RoutePage()
class TitleDetailPage extends StatelessWidget {
  /// Opens details using a source address or library UUID.
  const TitleDetailPage({required this.target, super.key});

  /// The address resolved by the page's Cubit.
  final TitleDetailTarget target;

  TitleDetailCubit _create(BuildContext context) {
    final cubit = TitleDetailCubit(
      library: context.deps.library,
    );
    unawaited(cubit.load(target));
    return cubit;
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    key: ObjectKey(target),
    create: _create,
    child: const TitleDetailReadingScope(child: _TitleDetailBody()),
  );
}

class _TitleDetailBody extends StatelessWidget {
  const _TitleDetailBody();

  Future<void> _bookmark(BuildContext context) {
    final owner = context.read<TitleDetailCubit>();
    final opened = owner.state.data?.entry?.target;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: TitleDetailBookmarkDialog(target: opened),
      ),
    );
  }

  Future<void> _menu(BuildContext context) async {
    final route = ModalRoute.of(context);
    final bookmark = await showTitleDetailMenuOverlay(context);
    if (bookmark && context.mounted && route?.isCurrent == true) await _bookmark(context);
  }

  Future<void> _retry(BuildContext context) => context.read<TitleDetailCubit>().refresh();

  void _showError(BuildContext context, AppFailure? failure) {
    if (failure == null) return;
    final message = failure.toMessage(Translations.of(context));
    ScaffoldMessengerHelper.showError(
      context: context,
      title: message.title,
      subtitle: message.description,
    );
  }

  @override
  Widget build(BuildContext context) => MultiBlocListener(
    listeners: [
      BlocListener<TitleDetailCubit, TitleDetailState>(
        listenWhen: (a, b) => b.data != null && b.error != null && a.error != b.error,
        listener: (context, state) => _showError(context, state.error),
      ),
      BlocListener<TitleDetailCubit, TitleDetailState>(
        listenWhen: (a, b) => b.ratingError != null && a.ratingError != b.ratingError,
        listener: (context, state) => _showError(context, state.ratingError),
      ),
    ],
    child: BlocSelector<TitleDetailCubit, TitleDetailState, TitleDetailData?>(
      selector: (state) => state.data,
      builder: (context, data) {
        if (data == null) {
          return BlocBuilder<TitleDetailCubit, TitleDetailState>(
            buildWhen: (a, b) =>
                a.error != b.error || a.status != b.status || a.blocked != b.blocked,
            builder: (context, state) {
              final t = Translations.of(context);
              if (state.blocked case final blocked?) {
                return Scaffold(
                  appBar: AppBar(),
                  body: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SaText(
                            blocked is Membership$Ambiguous
                                ? t.titleDetail.ambiguous
                                : t.titleDetail.pending,
                          ),
                          if (state.conflict case final source?)
                            SaPrimaryButton(
                              onPressed: () =>
                                  context.router.root.push(ConflictReviewRoute(source: source)),
                              child: SaText(t.library.conflicts.review),
                            ),
                          SaTextButton(
                            onPressed: () => _bookmark(context),
                            child: SaText(t.titleDetail.bookmarkDialog.remove),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              final message = state.error?.toMessage(t);
              return message == null
                  ? const TitleDetailPlaceholder.loading()
                  : TitleDetailPlaceholder.error(
                      title: message.title,
                      description: message.description,
                      retryLabel: t.common.refresh,
                      onRetry: () => _retry(context),
                    );
            },
          );
        }
        final entry = data.entry;
        final t = Translations.of(context);
        final title = data.metadata.value(
          MetadataField.title,
          LocaleTag.tryParse(t.$meta.locale.languageTag)!,
        )!;
        final headerAction = entry == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BlocSelector<TitleDetailCubit, TitleDetailState, SourceKey?>(
                    selector: (state) => state.conflict,
                    builder: (context, source) => source == null
                        ? const SizedBox.shrink()
                        : SaIconButton(
                            tooltip: t.library.conflicts.review,
                            icon: const SaIcon(
                              icon: SaIconSource.material(Icons.difference_outlined),
                            ),
                            onPressed: () =>
                                context.router.root.push(ConflictReviewRoute(source: source)),
                          ),
                  ),
                  SaIconButton(
                    tooltip: t.titleDetail.transfer.change,
                    onPressed: () => context.router.push(
                      SourceTransferRoute(origin: entry.target, query: title),
                    ),
                    icon: const SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowDataTransferVertical),
                    ),
                  ),
                ],
              );
        void edit() =>
            context.router.push(MetadataEditorRoute(id: entry!.id, opened: entry.target));
        return context.isTabletOrLarger
            ? TitleDetailWideLayout(
                data: data.metadata,
                refreshAction: BlocSelector<TitleDetailCubit, TitleDetailState, bool>(
                  selector: (state) => state.status == TitleDetailStatus.loading,
                  builder: (context, loading) => SaIconButton(
                    tooltip: t.common.refresh,
                    onPressed: loading ? null : () => _retry(context),
                    icon: const SaIcon(
                      icon: SaIconSource.huge(HugeIconsStrokeRounded.refresh04, strokeWidth: 2),
                    ),
                  ),
                ),
                sideActions: Column(
                  children: [
                    TitleDetailReadingSection(title: title),
                    SaTextButton(
                      onPressed: () => _bookmark(context),
                      child: SaText(t.titleDetail.bookmarkDialog.title),
                    ),
                  ],
                ),
                rating: TitleDetailPersonalRating(
                  wide: true,
                  rating: data.metadata.sourceDetails.rating,
                  scoredBy: data.metadata.sourceDetails.scoredBy,
                ),
                note: const TitleDetailNoteSection(),
                onEdit: entry == null ? null : edit,
                headerAction: headerAction,
              )
            : TitleDetailNarrowLayout(
                data: data.metadata,
                onMenuPressed: () => _menu(context),
                onEdit: entry == null ? null : edit,
                headerAction: headerAction,
                onRefresh: () => _retry(context),
                personalRating: const TitleDetailPersonalRating(),
                reading: TitleDetailReadingSection(title: title),
                note: const TitleDetailNoteSection(),
              );
      },
    ),
  );
}
