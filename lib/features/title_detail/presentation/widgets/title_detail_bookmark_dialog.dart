import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/title_detail/presentation/bloc/title_detail_cubit.dart';
import 'package:shinga/features/titles/extensions/bookmark_icon_x.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selects one live persisted bookmark and closes only after saving.
class TitleDetailBookmarkDialog extends StatefulWidget {
  /// Uses the detail page's membership and dictionary owner.
  const TitleDetailBookmarkDialog({required this.cubit, super.key});

  /// Owner of bookmark publication.
  final TitleDetailCubit cubit;

  @override
  State<TitleDetailBookmarkDialog> createState() => _TitleDetailBookmarkDialogState();
}

class _TitleDetailBookmarkDialogState extends State<TitleDetailBookmarkDialog> {
  bool _saving = false;
  bool _failed = false;

  void _cancel() => Navigator.of(context).pop();

  Future<void> _select(String id) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.cubit.bookmark(id);
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return PopScope(
      canPop: !_saving,
      child: SaAppDialog(
        title: SaText(t.titleDetail.bookmarkDialog.title),
        constraints: const BoxConstraints(maxWidth: 480),
        content: SizedBox(
          width: 400,
          child: BlocBuilder<TitleDetailCubit, TitleDetailState>(
            bloc: widget.cubit,
            buildWhen: (a, b) =>
                a.bookmarks != b.bookmarks ||
                a.bookmarksLoading != b.bookmarksLoading ||
                a.data?.entry?.userState.bookmarkId != b.data?.entry?.userState.bookmarkId,
            builder: (_, state) => ListView(
              shrinkWrap: true,
              children: [
                if (_failed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.s),
                    child: SaText(
                      t.titleDetail.editError,
                      style: AppTextStyle.body.copyWith(color: context.colors.error),
                    ),
                  ),
                if (_saving || state.bookmarksLoading) const SaProgressIndicator(),
                for (final bookmark in state.bookmarks)
                  SaListTile(
                    enabled: !_saving,
                    tileColor: Colors.transparent,
                    leading: SaIcon(
                      icon: bookmark.iconKey.icon,
                      color: Color(bookmark.argb),
                    ),
                    title: SaText(bookmark.i18n),
                    trailing: state.data?.entry?.userState.bookmarkId == bookmark.id
                        ? const SaIcon(icon: SaIconSource.material(Icons.check_rounded))
                        : null,
                    onTap: () => _select(bookmark.id),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          SaTextButton(onPressed: _saving ? null : _cancel, child: SaText(t.common.cancel)),
        ],
      ),
    );
  }
}
