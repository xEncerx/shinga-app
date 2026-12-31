import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Live bookmark action shared by the poster column and compact menu.
class TitleDetailBookmarkButton extends StatelessWidget {
  /// Opens the page's bookmark selector.
  const TitleDetailBookmarkButton({required this.onPressed, super.key});

  /// Called after activating the button.
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<TitleDetailCubit, TitleDetailState, LibraryBookmark?>(
        selector: (state) {
          final id = state.data?.entry?.userState.bookmarkId;
          return state.bookmarks.where((bookmark) => bookmark.id == id).firstOrNull;
        },
        builder: (context, bookmark) {
          final t = context.t;
          return SaButton.tonal(
            onPressed: onPressed,
            label: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.s8,
              children: [
                SaIcon(
                  icon: bookmark?.icon ?? AppIcons.add,
                  color: bookmark == null ? null : Color(bookmark.argb),
                ),
                Flexible(child: SaText(bookmark?.i18n(t) ?? t.titleDetail.bookmarkDialog.add)),
                const SaIcon(icon: AppIcons.expand, size: 16),
              ],
            ),
          );
        },
      );
}

/// Selects one live persisted bookmark and closes only after saving.
class TitleDetailBookmarkDialog extends StatefulWidget {
  /// Captures the membership targeted by this dialog.
  const TitleDetailBookmarkDialog({required this.target, super.key});

  /// Current library membership, if any.
  final EntryTarget? target;

  @override
  State<TitleDetailBookmarkDialog> createState() => _TitleDetailBookmarkDialogState();
}

class _TitleDetailBookmarkDialogState extends State<TitleDetailBookmarkDialog> {
  final _session = Object();
  late final EntryTarget? _target = widget.target;
  bool _confirming = false;

  void _cancel() => Navigator.of(context).pop();

  Future<void> _confirmRemoval(DeletionSelection selection) async {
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
        child: _RemoveTitleDialog(selection: selection),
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
          insetPadding: const EdgeInsets.all(AppSpacing.s16),
          content: SizedBox(
            width: 400,
            child: CustomScrollView(
              shrinkWrap: true,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (failed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                          child: SaText(
                            mutation.failure.toMessage(t).description,
                            style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                          ),
                        ),
                      if (saving || state.bookmarksLoading) const SaProgressIndicator(),
                      if (state.blocked != null)
                        SaText(
                          state.blocked is Membership$Ambiguous
                              ? t.titleDetail.ambiguous
                              : t.titleDetail.pending,
                        ),
                    ],
                  ),
                ),
                if (state.blocked == null)
                  SaSliverListGroup(
                    itemCount: state.bookmarks.length,
                    itemBuilder: (context, index) {
                      final bookmark = state.bookmarks[index];
                      final selected = state.data?.entry?.userState.bookmarkId == bookmark.id;
                      return Semantics(
                        selected: selected,
                        child: SaListTile(
                          tileColor: selected ? context.colors.secondaryContainer : null,
                          enabled: !saving && !_confirming,
                          leading: SaIcon(
                            icon: bookmark.icon,
                            color: Color(bookmark.argb),
                          ),
                          title: SaText(bookmark.i18n(t)),
                          trailing: selected ? const SaIcon(icon: AppIcons.check) : null,
                          onTap: () => unawaited(
                            context.read<TitleDetailCubit>().submitBookmark(
                              _session,
                              _target,
                              bookmark.id,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                if (state.deletion case final selection?
                    when _target == null ||
                        selection.key == _target.key && selection.ids.contains(_target.id))
                  SliverPadding(
                    padding: const EdgeInsets.only(top: AppSpacing.s16),
                    sliver: SliverToBoxAdapter(
                      child: SaListTile.standalone(
                        enabled: !saving && !_confirming,
                        leading: SaIcon(
                          icon: AppIcons.delete,
                          color: context.colors.error,
                        ),
                        title: SaText(
                          t.titleDetail.bookmarkDialog.remove,
                          style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                        ),
                        onTap: () => _confirmRemoval(selection),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            SaButton.text(
              onPressed: saving || _confirming ? null : _cancel,
              label: SaText(t.common.cancel),
            ),
          ],
        ),
      );
    },
  );
}

class _RemoveTitleDialog extends StatefulWidget {
  const _RemoveTitleDialog({required this.selection});

  final DeletionSelection selection;

  @override
  State<_RemoveTitleDialog> createState() => _RemoveTitleDialogState();
}

class _RemoveTitleDialogState extends State<_RemoveTitleDialog> {
  final _session = Object();

  late DeletionSelection _shown = widget.selection;
  bool _changed = false;
  void _remove() {
    final owner = context.read<TitleDetailCubit>();
    final current = owner.state.deletion;
    if (current == null || current.key != _shown.key) return;
    if (!setEquals(current.ids, _shown.ids)) {
      setState(() {
        _shown = current;
        _changed = true;
      });
      return;
    }
    unawaited(owner.submitRemove(_session, _shown));
  }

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
          scrollable: true,
          constraints: const BoxConstraints(maxWidth: 480),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_changed || !setEquals(_shown.ids, state.deletion?.ids))
                SaText(t.titleDetail.changed),
              SaText(
                _shown.ids.length > 1
                    ? t.titleDetail.copies(count: _shown.ids.length)
                    : t.titleDetail.removeDialog.description,
              ),
              if (failed)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s8),
                  child: SaText(
                    mutation.failure.toMessage(t).description,
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                  ),
                ),
              if (saving) const SaProgressIndicator(),
            ],
          ),
          actions: [
            SaButton.text(
              onPressed: saving ? null : () => Navigator.of(context).pop(),
              label: SaText(t.common.cancel),
            ),
            SaButton.text(
              tone: SaButtonTone.destructive,
              onPressed: saving || state.deletion?.key != _shown.key ? null : _remove,
              label: SaText(t.common.delete),
            ),
          ],
        ),
      );
    },
  );
}
