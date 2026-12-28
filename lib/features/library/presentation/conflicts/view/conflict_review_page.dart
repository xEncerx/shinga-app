import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/conflicts/state/conflict_controller.dart';
import 'package:shinga/features/library/presentation/conflicts/view/conflict_comparison.dart';
import 'package:shinga/features/library/presentation/widgets/library_cover_image.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Local review workspace available without a connection or membership.
@RoutePage()
final class ConflictReviewPage extends StatelessWidget {
  /// Opens a specific collision if it still exists.
  const ConflictReviewPage({this.source, super.key});

  /// Optional logical address from a catalog or saved detail.
  final SourceKey? source;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => ConflictCubit(context.deps.library.store, source),
    child: const _Workspace(),
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace();
  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.read<ConflictCubit>().localize(Translations.of(context).$meta.locale.languageTag);
  }

  Future<void> _batch() async {
    final owner = context.read<ConflictCubit>();
    final batch = await owner.prepare();
    if (!mounted || batch == null || ModalRoute.of(context)?.isCurrent != true) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _Confirmation(batch),
    );
    if (mounted && confirmed == true) await owner.merge(batch);
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final conflictsT = t.library.conflicts;
    final owner = context.read<ConflictCubit>();
    return BlocBuilder<ConflictCubit, ConflictState>(
      builder: (context, state) => LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth >= AppBreakpoints.desktop &&
              constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(440);
          final detail = !wide && state.key != null;
          final page = state.page;
          final draft = state.draft;
          final loading = state.failed
              ? const SizedBox.shrink()
              : const Center(child: SaProgressIndicator());
          final list = page == null
              ? loading
              : page.total == 0
              ? SaStateMessage.empty(title: conflictsT.empty)
              : _Titles(
                  rows: page.rows,
                  total: page.total,
                  selected: state.key,
                  enabled: !state.busy,
                  onSelect: owner.open,
                  onMore: owner.more,
                );
          final comparison = draft == null
              ? loading
              : ConflictComparison(
                  draft: draft,
                  enabled: !state.busy && !state.failed && !draft.review.waiting,
                  onCompare: state.busy || state.failed ? null : owner.compare,
                  onChoose: (id) => owner.choose(selected: id),
                  onFill: (fill) => owner.choose(fill: fill),
                  onKeep: () => owner.keep(draft),
                );
          return PopScope(
            canPop: !detail && !state.busy,
            onPopInvokedWithResult: (popped, result) {
              if (!popped && detail) owner.open(null);
            },
            child: Scaffold(
              appBar: AppBar(
                title: SaText(conflictsT.title),
                leading: detail ? SaBackButton(onPressed: () => owner.open(null)) : null,
                actions: [
                  if (page != null && page.total > 0)
                    MenuAnchor(
                      builder: (_, menu, _) => SaIconButton(
                        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                        icon: const SaIcon(icon: SaIconSource.material(Icons.more_vert)),
                        onPressed: state.busy || state.failed
                            ? null
                            : () => menu.isOpen ? menu.close() : menu.open(),
                      ),
                      menuChildren: [
                        MenuItemButton(onPressed: _batch, child: SaText(conflictsT.batch)),
                      ],
                    ),
                ],
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    if (state.busy) const LinearProgressIndicator(),
                    if (state.failed || state.changed)
                      Flexible(
                        child: SingleChildScrollView(
                          child: Semantics(
                            liveRegion: true,
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.m),
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  SaText.icon(
                                    state.failed ? conflictsT.failed : conflictsT.changed,
                                    icon: const SaIconSource.material(Icons.warning_rounded),
                                  ),
                                  if (state.failed)
                                    SaTextButton(
                                      onPressed: owner.retry,
                                      child: SaText(t.common.retry),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      flex: 4,
                      child: wide && (page?.total ?? 0) > 0
                          ? _Split(
                              list: list,
                              detail: state.key == null
                                  ? SaStateMessage.empty(title: conflictsT.select)
                                  : comparison,
                            )
                          : detail
                          ? comparison
                          : list,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Split extends StatelessWidget {
  const _Split({required this.list, required this.detail});
  final Widget list;
  final Widget detail;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(flex: 2, child: list),
      Expanded(flex: 5, child: detail),
    ],
  );
}

class _Titles extends StatelessWidget {
  const _Titles({
    required this.rows,
    required this.total,
    required this.selected,
    required this.enabled,
    required this.onSelect,
    required this.onMore,
  });
  final List<ConflictSummary> rows;
  final int total;
  final SourceKey? selected;
  final bool enabled;
  final ValueChanged<SourceKey> onSelect;
  final VoidCallback onMore;
  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return ListView.separated(
      key: const PageStorageKey('conflict-list'),
      primary: false,
      padding: const EdgeInsets.all(AppSpacing.s),
      itemCount: rows.length + (rows.length < total ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.s),
      itemBuilder: (context, index) {
        if (index == rows.length) {
          return Center(
            child: SaTextButton(onPressed: onMore, child: SaText(t.common.loadMore)),
          );
        }
        final row = rows[index];
        final sourceName =
            context.deps.pluginManager.installed
                .where((plugin) => plugin.reference.pluginId == row.key.pluginId)
                .firstOrNull
                ?.manifest
                .name ??
            row.key.pluginId;
        return Semantics(
          selected: selected == row.key,
          child: SaListTile(
            enabled: enabled,
            contentPadding: const EdgeInsets.all(AppSpacing.m),
            leading: LibraryCoverImage(
              entryId: row.title.id,
              cover: row.title.cover,
              width: 48,
              height: 72,
            ),
            title: SaText(row.title.title, style: AppTextStyle.titleM),
            subtitle: SaText(
              t.library.conflicts.copies(source: sourceName, count: row.copies),
            ),
            trailing: selected == row.key
                ? const SaIcon(icon: SaIconSource.material(Icons.chevron_right))
                : null,
            onTap: () => onSelect(row.key),
          ),
        );
      },
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation(this.batch);
  final ConflictBatch batch;
  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final conflictsT = t.library.conflicts;
    return SaAppDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 480),
      title: SaText(conflictsT.confirm),
      content: SaText(
        conflictsT.summary(eligible: batch.eligible, total: batch.total, count: batch.removals),
      ),
      actions: [
        SaTextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: SaText(t.common.cancel),
        ),
        if (batch.eligible > 0)
          SaPrimaryButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: SaText(conflictsT.merge),
          ),
      ],
    );
  }
}
