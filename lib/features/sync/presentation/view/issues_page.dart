import 'package:auto_route/auto_route.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/features/sync/presentation/widgets/sync_controls.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:shinga_library/shinga_library.dart' show LibraryIssue, ObjectKind, PreparedCover;
import 'package:ui_kit/ui_kit.dart';

/// Published damage and confirmed missing incoming dependencies.
@RoutePage()
class SyncIssuesPage extends StatelessWidget {
  /// Opens bounded localized repair rows.
  const SyncIssuesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final damageT = syncT.damage;
    final sync = context.watch<SyncCubit>();
    final state = sync.state;
    return SaNavigationScaffold(
      appBar: AppBar(leading: const SaBackButton(), title: SaText(syncT.issues)),
      body: ListView(
        key: ValueKey(state.issueOffset),
        padding: MediaQuery.paddingOf(context) + const EdgeInsets.all(AppSpacing.s12),
        children: [
          if (state.problem != null) SyncAlert(state),
          if (state.issueCount == 0) Center(child: SaText(damageT.done)),
          for (final kind in [ObjectKind.cover, ObjectKind.snapshot])
            if (state.issues.any((issue) => issue.kind == kind)) ...[
              SaText(
                kind == ObjectKind.cover ? damageT.cover : damageT.library,
                style: AppTextStyle.titleSmall,
              ),
              for (final issue in state.issues.where((issue) => issue.kind == kind))
                _Repair(issue, state),
            ],
          if (state.issueOffset != 0 || state.issueCount > state.issues.length)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SaIconButton.standard(
                  tooltip: MaterialLocalizations.of(context).previousPageTooltip,
                  onPressed: state.issueOffset > 0 ? () => sync.issuePage(next: false) : null,
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.arrowLeft01),
                ),
                SaText(
                  '${state.issueOffset + 1}–${state.issueOffset + state.issues.length} / ${state.issueCount}',
                ),
                SaIconButton.standard(
                  tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                  onPressed: state.issueOffset + state.issues.length < state.issueCount
                      ? () => sync.issuePage(next: true)
                      : null,
                  icon: AppIcons.forward,
                ),
              ],
            ),
          if (state.enabled && state.issueCount > 0)
            SaButton.filled(
              onPressed: state.busy ? null : sync.retry,
              label: SaText(t.common.retry),
            ),
        ],
      ),
    );
  }
}

enum _RepairAction { retry, replace, restore }

class _Repair extends StatelessWidget {
  const _Repair(this.issue, this.state);
  final LibraryIssue issue;
  final SyncState state;
  @override
  Widget build(BuildContext context) {
    final damageT = context.t.sync.damage;
    final cover = issue.kind == ObjectKind.cover;
    return SaListTile(
      leading: SaIcon(
        icon: cover
            ? const SaIconSource.huge(HugeIconsStrokeRounded.imageNotFound01)
            : AppIcons.book,
      ),
      title: SaText(issue.title),
      subtitle: SaText(damageT.missing),
      trailing: cover && issue.target != null ? const SaIcon(icon: AppIcons.forward) : null,
      onTap: cover && issue.target != null && !state.busy ? () => _choose(context) : null,
    );
  }

  Future<void> _choose(BuildContext context) async {
    final t = context.t;
    final damageT = t.sync.damage;
    final sync = context.read<SyncCubit>();
    final assets = context.deps.library.assets;
    final action = await showSaAdaptiveSurface<_RepairAction>(
      context: context,
      barrierLabel: t.common.close,
      builder: (context) => SaAdaptiveSurface(
        title: issue.title,
        closeLabel: t.common.close,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.enabled)
              SaListTile(
                title: SaText(t.common.retry),
                leading: const SaIcon(
                  icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowReloadHorizontal),
                ),
                onTap: () => Navigator.pop(context, _RepairAction.retry),
              ),
            SaListTile(
              title: SaText(damageT.replace),
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.image01)),
              onTap: () => Navigator.pop(context, _RepairAction.replace),
            ),
            SaListTile(
              title: SaText(damageT.restore),
              leading: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.rotateCcw)),
              onTap: () => Navigator.pop(context, _RepairAction.restore),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    if (action == _RepairAction.retry) {
      await sync.retry();
      return;
    }
    final replace = action == _RepairAction.replace;
    PreparedCover? prepared;
    if (replace) {
      try {
        final file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(extensions: ['png', 'jpg', 'jpeg', 'webp']),
          ],
        );
        if (file == null) return;
        prepared = await assets.prepareCover(file.path);
      } on Exception {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: SaText(damageT.failed)));
        }
        return;
      }
    }
    if (context.mounted &&
        await confirmSync(
          context,
          title: issue.title,
          description: damageT.confirm,
          accept: replace ? damageT.replace : damageT.restore,
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.image01),
        )) {
      await sync.repair(issue, prepared);
    }
  }
}
