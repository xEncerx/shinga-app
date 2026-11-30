import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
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
      catalog: context.deps.sourceCatalog,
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

  Future<void> _bookmark(BuildContext context) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) {
      final owner = context.read<TitleDetailCubit>();
      return BlocBuilder<TitleDetailCubit, TitleDetailState>(
        bloc: owner,
        builder: (_, state) => TitleDetailBookmarkDialog(
          bookmarks: state.bookmarks,
          loading: state.bookmarksLoading,
          selectedId: state.data?.entry?.userState.bookmarkId,
          entryId: state.data?.entry?.id,
          onSelect: owner.bookmark,
          onRemove: owner.remove,
        ),
      );
    },
  );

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
      BlocListener<TitleDetailCubit, TitleDetailState>(
        listenWhen: (a, b) => b.bookmarksError != null && a.bookmarksError != b.bookmarksError,
        listener: (context, state) => _showError(context, state.bookmarksError),
      ),
    ],
    child: BlocSelector<TitleDetailCubit, TitleDetailState, TitleDetailData?>(
      selector: (state) => state.data,
      builder: (context, data) {
        if (data == null) return _TitleDetailEmpty(onRetry: () => _retry(context));
        final entry = data.entry;
        void edit() => context.router.push(MetadataEditorRoute(id: entry!.id));
        return context.isTabletOrLarger
            ? TitleDetailWideLayout(
                data: data.metadata,
                onBookmarkPressed: () => _bookmark(context),
                onEdit: entry == null ? null : edit,
              )
            : TitleDetailNarrowLayout(
                data: data.metadata,
                onMenuPressed: () => _menu(context),
                onEdit: entry == null ? null : edit,
              );
      },
    ),
  );
}

class _TitleDetailEmpty extends StatelessWidget {
  const _TitleDetailEmpty({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: const SaBackButton()),
    body: Center(
      child: BlocBuilder<TitleDetailCubit, TitleDetailState>(
        buildWhen: (a, b) => a.error != b.error || a.status != b.status,
        builder: (context, state) {
          final t = Translations.of(context);
          final message = state.error?.toMessage(t);
          return message == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.m,
                  children: [
                    const SizedBox(width: 160, child: SaProgressIndicator()),
                    SaText(t.common.loading, style: AppTextStyle.body),
                  ],
                )
              : SaStateMessage.error(
                  title: message.title,
                  description: message.description,
                  buttonText: t.common.refresh,
                  onPressed: onRetry,
                );
        },
      ),
    ),
  );
}
