import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/extensions/extensions.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selects one live persisted bookmark and closes only after saving.
class TitleDetailBookmarkDialog extends StatefulWidget {
  /// Displays live values and invokes the supplied publication action.
  const TitleDetailBookmarkDialog({
    required this.bookmarks,
    required this.loading,
    required this.selectedId,
    required this.onSelect,
    super.key,
  });

  /// Current dictionary projection.
  final List<LibraryBookmark> bookmarks;

  /// Whether the dictionary is loading.
  final bool loading;

  /// Currently selected bookmark.
  final String? selectedId;

  /// Publishes the selected bookmark.
  final Future<void> Function(String) onSelect;

  @override
  State<TitleDetailBookmarkDialog> createState() => _TitleDetailBookmarkDialogState();
}

class _TitleDetailBookmarkDialogState extends State<TitleDetailBookmarkDialog> {
  bool _saving = false;
  bool _failed = false;

  void _cancel() => context.router.pop();

  Future<void> _select(String id) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    try {
      await widget.onSelect(id);
      if (mounted && route != null && route.isActive) {
        navigator.removeRoute(route);
      }
    } on Object catch (error, stackTrace) {
      if (error is! AppFailure) {
        FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stackTrace));
      }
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
          child: ListView(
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
              if (_saving || widget.loading) const SaProgressIndicator(),
              for (final bookmark in widget.bookmarks)
                SaListTile(
                  enabled: !_saving,
                  tileColor: Colors.transparent,
                  leading: SaIcon(
                    icon: bookmark.iconKey.icon,
                    color: Color(bookmark.argb),
                  ),
                  title: SaText(bookmark.i18n(t)),
                  trailing: widget.selectedId == bookmark.id
                      ? const SaIcon(icon: SaIconSource.material(Icons.check_rounded))
                      : null,
                  onTap: () => _select(bookmark.id),
                ),
            ],
          ),
        ),
        actions: [
          SaTextButton(onPressed: _saving ? null : _cancel, child: SaText(t.common.cancel)),
        ],
      ),
    );
  }
}
