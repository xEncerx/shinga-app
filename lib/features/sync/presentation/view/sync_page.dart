import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/features/sync/presentation/widgets/review_badge.dart';
import 'package:shinga/features/sync/presentation/widgets/sync_controls.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The same workspace before and after membership, including offline review.
@RoutePage()
class SyncPage extends StatelessWidget {
  /// Opens the local synchronization workspace.
  const SyncPage({super.key});
  @override
  Widget build(BuildContext context) => BlocBuilder<SyncCubit, SyncState>(
    builder: (context, state) {
      final active = state.member != null;
      return SaNavigationScaffold(
        appBar: AppBar(
          leading: const SaBackButton(),
          title: SaText(context.t.sync.title),
          actions: [
            if (active && state.enabled && !state.blocked)
              SaIconButton.standard(
                tooltip: context.t.common.refresh,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                onPressed: state.busy ? null : context.read<SyncCubit>().retry,
              ),
            if (active && !state.blocked) _Actions(state),
          ],
        ),
        body: SyncBody(
          width: 920,
          child: Column(
            spacing: AppSpacing.s12,
            children: [
              if (state.problem != null) SyncAlert(state),
              if (state.busy) const SaLoadingIndicator(),
              if (active)
                _Dashboard(state)
              else ...[
                if (!state.blocked) _Start(state),
                if (state.conflicts > 0 || state.issueCount > 0) _Links(state, expanded: false),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _Start extends StatefulWidget {
  const _Start(this.state);
  final SyncState state;
  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  String? _name;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_name != null) return;
    final namesT = context.t.sync.names;
    final random = Random();
    _name =
        '${namesT.first[random.nextInt(namesT.first.length)]} ${namesT.last[random.nextInt(namesT.last.length)]}';
  }

  @override
  Widget build(BuildContext context) {
    final syncT = context.t.sync;
    final sync = context.read<SyncCubit>();
    final state = widget.state;
    if (state.joining) return const PendingJoin();
    return SyncColumns(
      first: Column(
        spacing: AppSpacing.s12,
        children: [
          SaIcon(
            icon: const SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
            size: 72,
            color: context.colors.primary,
          ),
          SaListTile(
            leading: SaIcon(icon: deviceIcon(localDevice)),
            title: SaText(_name!),
            subtitle: SaText('${syncT.device.local} · ${deviceLabel(context.t, localDevice)}'),
            trailing: const SaIcon(icon: AppIcons.edit),
            onTap: () async {
              final name = await editName(context, _name!);
              if (name != null && mounted) setState(() => _name = name);
            },
          ),
        ],
      ),
      second: Column(
        spacing: AppSpacing.s12,
        children: [
          SyncAction(
            syncT.create,
            const SaIconSource.huge(HugeIconsStrokeRounded.addTeam),
            state.busy ? null : () => sync.create(_name!),
          ),
          SaButton.tonal(
            size: SaButtonSize.medium,
            onPressed: state.busy ? null : () => context.router.push(SyncJoinRoute(name: _name!)),
            icon: const SaIconSource.huge(HugeIconsStrokeRounded.qrCodeScan),
            label: SaText(syncT.join),
          ),
        ],
      ),
    );
  }
}

/// A durable application remains cancellable after leaving Join or restarting.
class PendingJoin extends StatelessWidget {
  /// Shows the original request rather than offering another submission.
  const PendingJoin({super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final pairT = t.sync.pair;
    final sync = context.watch<SyncCubit>();
    final state = sync.state;
    return Column(
      spacing: AppSpacing.s8,
      children: [
        const SaLoadingIndicator(),
        SaText(pairT.waiting),
        SaButton.outlined(
          onPressed: state.busy ? null : sync.cancel,
          label: SaText(t.common.cancel),
        ),
        if (state.problem != null)
          SaButton.text(
            onPressed: state.busy
                ? null
                : () async {
                    if (await confirmSync(
                      context,
                      title: pairT.abandon,
                      description: pairT.abandonBody,
                      accept: pairT.abandon,
                      destructive: true,
                    )) {
                      await sync.cancel(abandon: true);
                    }
                  },
            label: SaText(pairT.abandon),
          ),
      ],
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions(this.state);
  final SyncState state;
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final sync = context.read<SyncCubit>();
    return PopupMenuButton<int>(
      enabled: !state.busy,
      itemBuilder: (_) => [
        PopupMenuItem(value: 0, child: SaText(syncT.rename)),
        if (state.enabled) PopupMenuItem(value: 1, child: SaText(syncT.check)),
        PopupMenuItem(value: 2, child: SaText(syncT.leave)),
      ],
      onSelected: (value) async {
        switch (value) {
          case 0:
            final name = await editName(context, state.name!);
            if (name != null && name != state.name) await sync.rename(name);
          case 1:
            if (await confirmSync(
              context,
              title: syncT.check,
              description: syncT.checkBody,
              accept: t.common.ok,
            )) {
              await sync.retry(full: true);
            }
          case 2:
            if (await confirmSync(
              context,
              title: syncT.leave,
              description: syncT.leaveBody,
              accept: syncT.leave,
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.logout01),
              destructive: true,
            )) {
              await sync.leave();
            }
        }
      },
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard(this.state);
  final SyncState state;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final expanded =
          constraints.maxWidth >=
          AppBreakpoints.desktop * MediaQuery.textScalerOf(context).scale(16) / 16;
      final status = _Status(state);
      final links = _Links(state, expanded: expanded);
      if (expanded) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.s16,
          children: [
            Expanded(flex: 4, child: status),
            Expanded(flex: 6, child: links),
          ],
        );
      }
      return Column(spacing: AppSpacing.s12, children: [status, links]);
    },
  );
}

class _Status extends StatelessWidget {
  const _Status(this.state);
  final SyncState state;
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final sync = context.read<SyncCubit>();
    return SaCard(
      color: context.colors.primaryContainer,

      child: Column(
        spacing: AppSpacing.s12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (state.status == SyncStatus.exchanging)
                const SaLoadingIndicator()
              else
                SaIcon(
                  icon: state.enabled
                      ? const SaIconSource.huge(HugeIconsStrokeRounded.arrowReloadHorizontal)
                      : const SaIconSource.huge(HugeIconsStrokeRounded.refreshCwOff),
                  size: 38,
                  color: context.colors.onPrimaryContainer,
                ),
              Semantics(
                label: syncT.switchLabel,
                child: Switch(
                  value: state.enabled,
                  onChanged: state.busy || state.blocked
                      ? null
                      : (value) async {
                          if (await confirmSync(
                            context,
                            title: value ? syncT.shareLibrary : syncT.pause,
                            description: value ? syncT.shareBody : syncT.pauseBody,
                            accept: t.common.ok,
                          )) {
                            await sync.enable(value);
                          }
                        },
                ),
              ),
            ],
          ),
          SaText(
            state.status.i18n(t),
            style: AppTextStyle.titleLarge.copyWith(color: context.colors.onPrimaryContainer),
          ),
          if (state.lastPass case final time?)
            SaText(
              syncT.status.last(time: contactTime(context, time)),
              style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onPrimaryContainer),
            ),
          if (state.devices.length == 1 && !state.blocked)
            SyncAction(
              syncT.invite,
              AppIcons.add,
              state.busy ? null : () => context.router.push(const SyncInviteRoute()),
            ),
        ],
      ),
    );
  }
}

class _Links extends StatelessWidget {
  const _Links(this.state, {required this.expanded});
  final SyncState state;
  final bool expanded;
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    return Column(
      spacing: AppSpacing.s8,
      children: [
        if (state.failedPeers.firstOrNull case final device?)
          SaListTile(
            title: SaText(device.name),
            subtitle: SaText(device.problem!.i18n(t)),
            leading: SaIcon(icon: AppIcons.warning, color: context.colors.error),
            trailing: SaIconButton.standard(
              tooltip: t.common.retry,
              onPressed: state.busy ? null : context.read<SyncCubit>().retry,
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
            ),
            onTap: () => context.router.push(const SyncDevicesRoute()),
          ),
        if (state.issueCount > 0)
          SaListTile(
            leading: SaIcon(icon: AppIcons.warning, color: context.colors.error),
            title: SaText(syncT.issues),
            trailing: Badge.count(count: state.issueCount),
            onTap: () => context.router.push(const SyncIssuesRoute()),
          ),
        if (state.member != null)
          SaListTile(
            leading: const SaIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
            ),
            title: SaText(syncT.devices),
            trailing: SaText('${state.devices.length}  ›'),
            onTap: () => context.router.push(const SyncDevicesRoute()),
            subtitle: expanded
                ? Column(
                    children: [
                      for (final device in state.devices.where((d) => d.id != state.member).take(3))
                        _Preview(
                          device.name,
                          device.problem?.i18n(t) ??
                              (device.connected ? syncT.device.online : syncT.status.offline),
                        ),
                    ],
                  )
                : null,
          ),
        if (state.member != null || state.conflicts > 0)
          SaListTile(
            leading: const ReviewBadge(
              child: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.gitBranch)),
            ),
            title: SaText(syncT.conflicts),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: () => context.router.root.push(ConflictReviewRoute()),
            subtitle: expanded
                ? Column(
                    children: [
                      for (final item in state.previews)
                        _Preview(item.title.title, syncT.versions(count: item.copies)),
                    ],
                  )
                : null,
          ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.name, this.detail);
  final String name;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.s8),
    child: Row(
      spacing: AppSpacing.s8,
      children: [
        Expanded(child: SaText(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        Flexible(child: SaText(detail)),
      ],
    ),
  );
}
