import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selects one live persisted bookmark and closes only after saving.
class TitleDetailBookmarkDialog extends StatefulWidget {
  /// Captures the membership targeted by this dialog.
  const TitleDetailBookmarkDialog({required this.entryId, super.key});

  /// Current library membership, if any.
  final String? entryId;

  @override
  State<TitleDetailBookmarkDialog> createState() => _TitleDetailBookmarkDialogState();
}

class _TitleDetailBookmarkDialogState extends State<TitleDetailBookmarkDialog> {
  final _session = Object();
  late final String? _membershipId = widget.entryId;
  bool _confirming = false;

  void _cancel() => context.router.pop();

  Future<void> _confirmRemoval(String id) async {
    final owner = context.read<TitleDetailCubit>();
    if (owner.state.mutation is TitleMutation$Pending || _confirming) return;
    setState(() => _confirming = true);
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    final removed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BlocProvider.value(
        value: owner,
        child: _RemoveTitleDialog(id: id),
      ),
    );
    if (!mounted) return;
    if (removed == true && route != null && route.isActive) {
      navigator.removeRoute(route);
    } else {
      setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<TitleDetailCubit, TitleDetailState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      if (state.mutation case TitleMutation$Success(:final session)
          when identical(session, _session)) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      }
    },
    builder: (context, state) {
      final mutation = state.mutation;
      final saving = mutation is TitleMutation$Pending && identical(mutation.session, _session);
      final failed = mutation is TitleMutation$Failure && identical(mutation.session, _session);
      final t = Translations.of(context);
      return PopScope(
        canPop: !saving && !_confirming,
        child: SaAppDialog(
          title: SaText(t.titleDetail.bookmarkDialog.title),
          constraints: const BoxConstraints(maxWidth: 480),
          content: SizedBox(
            width: 400,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (failed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.s),
                    child: SaText(
                      t.titleDetail.editError,
                      style: AppTextStyle.body.copyWith(color: context.colors.error),
                    ),
                  ),
                if (saving || state.bookmarksLoading) const SaProgressIndicator(),
                for (final bookmark in state.bookmarks)
                  SaListTile(
                    enabled: !saving && !_confirming,
                    tileColor: Colors.transparent,
                    leading: SaIcon(
                      icon: bookmark.iconKey.icon,
                      color: Color(bookmark.argb),
                    ),
                    title: SaText(bookmark.i18n(t)),
                    trailing: state.data?.entry?.userState.bookmarkId == bookmark.id
                        ? const SaIcon(icon: SaIconSource.material(Icons.check_rounded))
                        : null,
                    onTap: () => unawaited(
                      context.read<TitleDetailCubit>().submitBookmark(
                        _session,
                        _membershipId,
                        bookmark.id,
                      ),
                    ),
                  ),
                if (_membershipId case final id?) ...[
                  const Divider(),
                  SaListTile(
                    enabled: !saving && !_confirming,
                    tileColor: Colors.transparent,
                    leading: SaIcon(
                      icon: const SaIconSource.huge(HugeIconsStrokeRounded.trash),
                      color: context.colors.error,
                    ),
                    title: SaText(
                      t.titleDetail.bookmarkDialog.remove,
                      style: AppTextStyle.body.copyWith(color: context.colors.error),
                    ),
                    onTap: () => _confirmRemoval(id),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            SaTextButton(
              onPressed: saving || _confirming ? null : _cancel,
              child: SaText(t.common.cancel),
            ),
          ],
        ),
      );
    },
  );
}

class _RemoveTitleDialog extends StatefulWidget {
  const _RemoveTitleDialog({required this.id});

  final String id;

  @override
  State<_RemoveTitleDialog> createState() => _RemoveTitleDialogState();
}

class _RemoveTitleDialogState extends State<_RemoveTitleDialog> {
  final _session = Object();

  void _remove() => unawaited(context.read<TitleDetailCubit>().submitRemove(_session, widget.id));

  @override
  Widget build(BuildContext context) => BlocConsumer<TitleDetailCubit, TitleDetailState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      if (state.mutation case TitleMutation$Success(:final session)
          when identical(session, _session)) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route, true);
      }
    },
    builder: (context, state) {
      final mutation = state.mutation;
      final saving = mutation is TitleMutation$Pending && identical(mutation.session, _session);
      final failed = mutation is TitleMutation$Failure && identical(mutation.session, _session);
      final t = Translations.of(context);
      return PopScope(
        canPop: !saving,
        child: SaAppDialog(
          title: SaText(t.titleDetail.removeDialog.title),
          constraints: const BoxConstraints(maxWidth: 480),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SaText(t.titleDetail.removeDialog.description),
              if (failed)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s),
                  child: SaText(
                    t.titleDetail.removeDialog.error,
                    style: AppTextStyle.body.copyWith(color: context.colors.error),
                  ),
                ),
              if (saving) const SaProgressIndicator(),
            ],
          ),
          actions: [
            SaTextButton(
              onPressed: saving ? null : () => context.router.pop(),
              child: SaText(t.common.cancel),
            ),
            SaTextButton(
              onPressed: saving ? null : _remove,
              child: SaText(t.common.delete),
            ),
          ],
        ),
      );
    },
  );
}
