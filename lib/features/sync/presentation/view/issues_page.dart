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
    final sync = context.read<SyncCubit>();
    final issues = context.selectSync((state) => state.issues);
    final (offset, count, busy, enabled, problem, retrying) = context.selectSync(
      (state) => (
        state.issueOffset,
        state.issueCount,
        state.busy,
        state.enabled,
        state.problem != null,
        state.operation == SyncOperation.retrying,
      ),
    );
    return SaNavigationScaffold(
      appBar: AppBar(leading: const SaBackButton(), title: SaText(syncT.issues)),
      body: SyncBody(
        key: ValueKey(offset),
        center: count == 0,
        child: Column(
          spacing: AppSpacing.s16,
          children: [
            if (problem) const SyncAlert(),
            if (count == 0) SaStateMessage.success(title: damageT.done),
            for (final kind in [ObjectKind.cover, ObjectKind.snapshot])
              if (issues.any((issue) => issue.kind == kind))
                SaSection(
                  title: SaText(kind == ObjectKind.cover ? damageT.cover : damageT.library),
                  child: SaListGroup(
                    children: [
                      for (final issue in issues)
                        if (issue.kind == kind) _Repair(issue, busy: busy, enabled: enabled),
                    ],
                  ),
                ),
            if (offset != 0 || count > issues.length)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SaIconButton.standard(
                    tooltip: MaterialLocalizations.of(context).previousPageTooltip,
                    onPressed: offset > 0 ? () => sync.issuePage(next: false) : null,
                    icon: const SaIconSource.huge(HugeIconsStrokeRounded.arrowLeft01),
                  ),
                  SaText('${offset + 1}–${offset + issues.length} / $count'),
                  SaIconButton.standard(
                    tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                    onPressed: offset + issues.length < count
                        ? () => sync.issuePage(next: true)
                        : null,
                    icon: AppIcons.forward,
                  ),
                ],
              ),
            if (enabled && count > 0 && !problem)
              SaButton.tonal(
                isLoading: retrying,
                onPressed: busy ? null : () => reportSync(context, sync.retry()),
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                label: SaText(t.common.retry),
              ),
          ],
        ),
      ),
    );
  }
}

enum _RepairAction { retry, replace, restore }

class _Repair extends StatelessWidget {
  const _Repair(this.issue, {required this.busy, required this.enabled});

  final LibraryIssue issue;
  final bool busy;
  final bool enabled;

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
      onTap: cover && issue.target != null && !busy ? () => _choose(context) : null,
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
            if (enabled)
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
      await reportSync(context, sync.retry());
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
          ScaffoldMessengerHelper.showError(context: context, title: damageT.failed);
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
      if (context.mounted) await reportSync(context, sync.repair(issue, prepared));
    }
  }
}
