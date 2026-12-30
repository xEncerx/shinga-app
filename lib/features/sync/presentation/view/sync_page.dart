import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_content.dart';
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
  Widget build(BuildContext context) {
    final (active, blocked, opening, joining, alert, local) = context.selectSync((state) {
      return (
        state.member != null,
        state.blocked,
        state.operation == SyncOperation.opening,
        state.joining,
        state.showAlert,
        state.conflicts > 0 || state.issueCount > 0,
      );
    });
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.s24,
      children: [
        if (alert) const SyncAlert(),
        if (opening)
          const SaLoadingIndicator()
        else if (active)
          const SyncColumns(
            first: _Status(),
            second: _Links(),
            alignment: WrapCrossAlignment.center,
          )
        else
          _Start(key: const ValueKey('start'), blocked: blocked, joining: joining),
        if (!active && local) const _Links(),
      ],
    );
    return SettingsContent(
      title: context.t.sync.title,
      actions: [if (active && !blocked) const _Actions()],
      sliver: active
          ? SliverToBoxAdapter(child: content)
          : SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: SizedBox(width: double.infinity, child: content),
                ),
              ),
            ),
    );
  }
}

class _Start extends StatefulWidget {
  const _Start({required this.blocked, required this.joining, super.key});

  final bool blocked;
  final bool joining;

  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  late String _name = _suggest();

  String _suggest() {
    final namesT = context.t.sync.names;
    final random = Random();
    return '${namesT.first[random.nextInt(namesT.first.length)]} ${namesT.last[random.nextInt(namesT.last.length)]}';
  }

  @override
  Widget build(BuildContext context) {
    final syncT = context.t.sync;
    final sync = context.read<SyncCubit>();
    final operation = context.selectSync((state) => state.operation);
    if (widget.blocked) return const SizedBox.shrink();
    if (widget.joining) return const PendingJoin();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s12,
      children: [
        const Center(
          child: SaMotif(
            size: 152,
            child: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync)),
          ),
        ),
        Center(
          child: SaButton.text(
            size: SaButtonSize.medium,
            label: SaText(_name),
            icon: AppIcons.edit,
            iconAlignment: SaIconAlignment.end,
            onPressed: operation != null
                ? null
                : () async {
                    final name = await editName(context, _name);
                    if (name != null && mounted) setState(() => _name = name);
                  },
          ),
        ),
        const SizedBox(height: AppSpacing.s4),
        SaButton.filled(
          size: SaButtonSize.large,
          isLoading: operation == SyncOperation.creating,
          onPressed: operation == null ? () => reportSync(context, sync.create(_name)) : null,
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.addTeam),
          label: SaText(syncT.create),
        ),
        SaButton.tonal(
          size: SaButtonSize.large,
          onPressed: operation == null
              ? () => context.router.push(SyncJoinRoute(name: _name))
              : null,
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.qrCodeScan),
          label: SaText(syncT.join),
        ),
      ],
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
    final sync = context.read<SyncCubit>();
    final (busy, failed) = context.selectSync((state) => (state.busy, state.problem != null));
    return Column(
      spacing: AppSpacing.s16,
      children: [
        if (!failed) const SaLoadingIndicator(),
        SaText(pairT.waiting, textAlign: TextAlign.center, style: AppTextStyle.titleLarge),
        SaButtonGroup(
          children: [
            SaButton.outlined(
              onPressed: busy ? null : () => reportSync(context, sync.cancel()),
              label: SaText(t.common.cancel),
            ),
            if (failed)
              SaButton.text(
                tone: SaButtonTone.destructive,
                onPressed: busy
                    ? null
                    : () async {
                        if (await confirmSync(
                              context,
                              title: pairT.abandon,
                              description: pairT.abandonBody,
                              accept: pairT.abandon,
                              destructive: true,
                            ) &&
                            sync.state.joining &&
                            context.mounted) {
                          await reportSync(context, sync.cancel(abandon: true));
                        }
                      },
                label: SaText(pairT.abandon),
              ),
          ],
        ),
      ],
    );
  }
}

enum _Action { rename, check, leave }

class _Actions extends StatelessWidget {
  const _Actions();

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final sync = context.read<SyncCubit>();
    final (enabled, operation, member, name, alert) = context.selectSync((state) {
      return (state.enabled, state.operation, state.member, state.name, state.showAlert);
    });
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (enabled && !alert)
          SaIconButton.standard(
            tooltip: t.common.refresh,
            isLoading: operation == SyncOperation.retrying,
            icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
            onPressed: operation == null ? () => reportSync(context, sync.retry()) : null,
          ),
        PopupMenuButton<_Action>(
          icon: const SaIcon(icon: AppIcons.more),
          enabled: operation == null,
          itemBuilder: (_) => [
            if (name != null) PopupMenuItem(value: _Action.rename, child: SaText(syncT.rename)),
            if (enabled) PopupMenuItem(value: _Action.check, child: SaText(syncT.check)),
            PopupMenuItem(value: _Action.leave, child: SaText(syncT.leave)),
          ],
          onSelected: (action) async {
            switch (action) {
              case _Action.rename:
                if (name == null) return;
                final changed = await editName(context, name);
                if (changed != null && changed != name && sync.state.member == member) {
                  if (context.mounted) await reportSync(context, sync.rename(changed));
                }
              case _Action.check:
                if (await confirmSync(
                      context,
                      title: syncT.check,
                      description: syncT.checkBody,
                      accept: t.common.ok,
                    ) &&
                    sync.state.member == member &&
                    sync.state.enabled) {
                  if (context.mounted) await reportSync(context, sync.retry(full: true));
                }
              case _Action.leave:
                if (await confirmSync(
                      context,
                      title: syncT.leave,
                      description: syncT.leaveBody,
                      accept: syncT.leave,
                      icon: const SaIconSource.huge(HugeIconsStrokeRounded.logout01),
                      destructive: true,
                    ) &&
                    sync.state.member == member) {
                  if (context.mounted) await reportSync(context, sync.leave());
                }
            }
          },
        ),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status();

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final sync = context.read<SyncCubit>();
    final (status, enabled, blocked, operation, last, member) = context.selectSync((state) {
      return (
        state.status,
        state.enabled,
        state.blocked,
        state.operation,
        state.lastPass,
        state.member,
      );
    });
    final transition = switch (operation) {
      SyncOperation.enabling => syncT.status.enabling,
      SyncOperation.disabling => syncT.status.disabling,
      _ => null,
    };
    final colors = context.colors;
    final foreground = enabled ? colors.onPrimaryContainer : colors.onSurface;
    return Material(
      color: enabled ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(AppRadius.r32),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: transition != null || status == SyncStatus.exchanging
                        ? SaLoadingIndicator(size: 42, color: foreground)
                        : SaIcon(
                            icon: switch (status) {
                              SyncStatus.off => const SaIconSource.huge(
                                HugeIconsStrokeRounded.refreshCwOff,
                              ),
                              SyncStatus.blocked => AppIcons.warning,
                              SyncStatus.synchronized => AppIcons.success,
                              _ => const SaIconSource.huge(
                                HugeIconsStrokeRounded.arrowReloadHorizontal,
                              ),
                            },
                            size: 44,
                            color: foreground,
                          ),
                  ),
                ),
                Semantics(
                  label: syncT.switchLabel,
                  child: Switch(
                    value: enabled,
                    onChanged: operation != null || blocked
                        ? null
                        : (value) async {
                            if (await confirmSync(
                                  context,
                                  title: value ? syncT.shareLibrary : syncT.pause,
                                  description: value ? syncT.shareBody : syncT.pauseBody,
                                  accept: t.common.ok,
                                ) &&
                                sync.state.member == member &&
                                !sync.state.blocked) {
                              if (context.mounted) await reportSync(context, sync.enable(value));
                            }
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s24),
            SaText(
              transition ?? status.i18n(t),
              style: AppTextStyle.headlineSmall.emphasized.copyWith(color: foreground),
            ),
            if (last != null)
              SaText(
                syncT.status.last(time: contactTime(context, last)),
                style: AppTextStyle.bodyMedium.copyWith(color: foreground),
              ),
          ],
        ),
      ),
    );
  }
}

class _Links extends StatelessWidget {
  const _Links();

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final (active, online, total, failure, issues, review) = context.selectSync((state) {
      final peer = state.failedPeers.firstOrNull;
      return (
        state.member != null,
        state.onlineCount,
        state.remoteCount,
        peer == null ? null : (peer.name, peer.problem!),
        state.issueCount,
        state.conflicts > 0,
      );
    });
    return SaListGroup(
      children: [
        if (active)
          SaListTile(
            leading: const SaIcon(
              icon: SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
            ),
            title: SaText(syncT.devices),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SaText(syncT.onlineCount(online: online, total: total)),
                if (failure != null)
                  SaText(
                    '${failure.$1} · ${failure.$2.i18n(t)}',
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                  ),
              ],
            ),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: () => context.router.push(const SyncDevicesRoute()),
          ),
        if (active || review)
          SaListTile(
            leading: const ReviewBadge(
              child: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.gitBranch)),
            ),
            title: SaText(syncT.conflicts),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: () => context.router.root.push(ConflictReviewRoute()),
          ),
        if (issues > 0)
          SaListTile(
            leading: Badge.count(
              count: issues,
              child: SaIcon(icon: AppIcons.warning, color: context.colors.error),
            ),
            title: SaText(syncT.issues),
            trailing: const SaIcon(icon: AppIcons.forward),
            onTap: () => context.router.push(const SyncIssuesRoute()),
          ),
      ],
    );
  }
}
