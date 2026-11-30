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
    required this.entryId,
    required this.onRemove,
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

  /// Current library membership, if any.
  final String? entryId;

  /// Permanently removes the specified membership.
  final Future<void> Function(String) onRemove;

  @override
  State<TitleDetailBookmarkDialog> createState() => _TitleDetailBookmarkDialogState();
}

class _TitleDetailBookmarkDialogState extends State<TitleDetailBookmarkDialog> {
  bool _saving = false;
  bool _failed = false;
  bool _confirming = false;

  void _cancel() => context.router.pop();

  Future<void> _select(String id) async {
    if (_saving || _confirming) return;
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

  Future<void> _confirmRemoval(String id) async {
    if (_saving || _confirming) return;
    setState(() => _confirming = true);
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    final removed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RemoveTitleDialog(id: id, onRemove: widget.onRemove),
    );
    if (!mounted) return;
    if (removed == true && route != null && route.isActive) {
      navigator.removeRoute(route);
    } else {
      setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return PopScope(
      canPop: !_saving && !_confirming,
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
                  enabled: !_saving && !_confirming,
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
              if (widget.entryId case final id?) ...[
                const Divider(),
                SaListTile(
                  enabled: !_saving && !_confirming,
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
            onPressed: _saving || _confirming ? null : _cancel,
            child: SaText(t.common.cancel),
          ),
        ],
      ),
    );
  }
}

class _RemoveTitleDialog extends StatefulWidget {
  const _RemoveTitleDialog({required this.id, required this.onRemove});

  final String id;
  final Future<void> Function(String) onRemove;

  @override
  State<_RemoveTitleDialog> createState() => _RemoveTitleDialogState();
}

class _RemoveTitleDialogState extends State<_RemoveTitleDialog> {
  bool _saving = false;
  bool _failed = false;

  Future<void> _remove() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    try {
      await widget.onRemove(widget.id);
      if (mounted && route != null && route.isActive) {
        navigator.removeRoute(route, true);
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
        title: SaText(t.titleDetail.removeDialog.title),
        constraints: const BoxConstraints(maxWidth: 480),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SaText(t.titleDetail.removeDialog.description),
            if (_failed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.s),
                child: SaText(
                  t.titleDetail.removeDialog.error,
                  style: AppTextStyle.body.copyWith(color: context.colors.error),
                ),
              ),
            if (_saving) const SaProgressIndicator(),
          ],
        ),
        actions: [
          SaTextButton(
            onPressed: _saving ? null : () => context.router.pop(),
            child: SaText(t.common.cancel),
          ),
          SaTextButton(
            onPressed: _saving ? null : _remove,
            child: SaText(t.common.delete),
          ),
        ],
      ),
    );
  }
}
