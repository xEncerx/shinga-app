import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/features/sync/presentation/view/server_surface.dart';
import 'package:shinga/features/sync/presentation/widgets/sync_controls.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Live member administration. Discovery never contributes membership rows.
@RoutePage()
class SyncDevicesPage extends StatelessWidget {
  /// Opens the authenticated device roster.
  const SyncDevicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final deviceT = syncT.device;
    final devices = context.selectSync((state) => state.devices);
    final (member, blocked, busy, problem) = context.selectSync(
      (state) => (state.member, state.blocked, state.busy, state.problem != null),
    );
    final other = devices.where((row) => row.id != member);
    final names = <String>{};
    final duplicates = {
      for (final row in devices)
        if (!names.add(row.name)) row.name,
    };
    final enabled = !blocked && !busy;
    final current = SaSection(
      title: SaText(deviceT.local),
      child: SaListGroup(
        children: [
          for (final row in devices)
            if (row.id == member)
              _Device(row, self: true, enabled: enabled, duplicate: duplicates.contains(row.name)),
        ],
      ),
    );
    // Keyboard insets can temporarily hide the island without changing layout.
    final inset = SaNavigationInset.maybeOf(context);
    final floating = inset == null
        ? MediaQuery.sizeOf(context).shortestSide < AppBreakpoints.tablet
        : inset.leading == 0;
    final choices = <SaFloatingActionItem<_Add>>[
      (
        value: _Add.invite,
        icon: const SaIconSource.huge(HugeIconsStrokeRounded.qrCodeScan),
        label: syncT.inviteDevice,
      ),
      (value: _Add.server, icon: deviceIcon('server'), label: syncT.server.add),
    ];
    Future<void> select(_Add choice) async {
      final sync = context.read<SyncCubit>();
      final state = sync.state;
      if (member == null ||
          state.member != member ||
          state.blocked ||
          state.busy ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      switch (choice) {
        case _Add.invite:
          await context.router.push(const SyncInviteRoute());
        case _Add.server:
          final enrollment = sync.serverEnrollment();
          try {
            await showDialog<void>(
              context: context,
              builder: (_) => ServerSurface(enrollment),
            );
          } finally {
            enrollment.close();
          }
      }
    }

    final commonT = t.common;
    final fab = floating && member != null
        ? SaFloatingActionMenu<_Add>(
            key: ValueKey(member),
            tooltip: commonT.add,
            closeTooltip: commonT.close,
            items: choices,
            onSelected: enabled ? select : null,
          )
        : null;
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(syncT.devices), leading: const SaBackButton()),
      floatingActionButton: fab,
      body: SyncBody(
        child: Column(
          spacing: AppSpacing.s16,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (problem) const SyncAlert(),
            if (member != null) ...[
              SyncColumns(
                first: current,
                second: SaSection(
                  title: SaText(deviceT.others),
                  action: other.any((row) => row.problem != null) && !problem
                      ? SaIconButton.standard(
                          tooltip: commonT.retry,
                          icon: const SaIconSource.huge(HugeIconsStrokeRounded.refresh04),
                          onPressed: enabled
                              ? () => reportSync(context, context.read<SyncCubit>().retry())
                              : null,
                        )
                      : null,
                  child: floating && other.isEmpty
                      ? SaText(
                          deviceT.empty,
                          style: AppTextStyle.bodyMedium.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        )
                      : SaListGroup(
                          children: [
                            for (final row in other)
                              _Device(
                                row,
                                self: false,
                                enabled: enabled,
                                duplicate: duplicates.contains(row.name),
                              ),
                            if (!floating)
                              _AddRow(
                                key: ValueKey(member),
                                choices: choices,
                                onSelected: enabled ? select : null,
                              ),
                          ],
                        ),
                ),
              ),
              // The scroll content already accounts for the navigation island.
              if (fab != null)
                const SizedBox(height: SaFloatingActionMenu.size + kFloatingActionButtonMargin),
            ],
          ],
        ),
      ),
    );
  }
}

enum _Add { invite, server }

class _AddRow extends StatefulWidget {
  const _AddRow({required this.choices, required this.onSelected, super.key});

  final List<SaFloatingActionItem<_Add>> choices;
  final ValueChanged<_Add>? onSelected;

  @override
  State<_AddRow> createState() => _AddRowState();
}

class _AddRowState extends State<_AddRow> {
  VoidCallback? _dismiss;

  @override
  void didUpdateWidget(_AddRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onSelected == null) _dismiss?.call();
  }

  @override
  void dispose() {
    _dismiss?.call();
    super.dispose();
  }

  Future<void> _open() async {
    if (_dismiss != null || widget.onSelected == null || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context, rootNavigator: true).overlay!.context.findRenderObject()!
            as RenderBox;
    RelativeRect anchor() {
      final origin = box.localToGlobal(box.size.bottomLeft(Offset.zero), ancestor: overlay);
      return RelativeRect.fromRect(origin & box.size, Offset.zero & overlay.size);
    }

    var position = anchor();
    ModalRoute<_Add>? popup;
    void dismiss() {
      if (_dismiss == dismiss) _dismiss = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (popup case final route? when route.isActive) route.navigator!.removeRoute(route);
      });
    }

    _dismiss = dismiss;
    final choice = await showMenu<_Add>(
      context: context,
      useRootNavigator: true,
      positionBuilder: (menuContext, _) {
        // showMenu owns the route. Retain its identity, never pop an unrelated
        // dialog if the trigger disappears during a layout change.
        popup ??= ModalRoute.of<_Add>(menuContext);
        if (_dismiss != dismiss) {
          dismiss();
        } else if (box.attached && overlay.attached) {
          position = anchor();
        }
        return position;
      },
      requestFocus: true,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      items: [
        for (final item in widget.choices)
          PopupMenuItem(
            value: item.value,
            child: SaIconText(
              icon: SaIcon(icon: item.icon),
              label: SaText(item.label),
            ),
          ),
      ],
    );
    if (!mounted || _dismiss != dismiss) return;
    _dismiss = null;
    if (choice != null) widget.onSelected?.call(choice);
  }

  @override
  Widget build(BuildContext context) => SaListTile(
    enabled: widget.onSelected != null,
    onTap: widget.onSelected == null ? null : _open,
    tileColor: context.colors.secondaryContainer,
    title: Center(
      child: SaIconText(
        icon: const SaIcon(icon: AppIcons.add),
        label: SaText(context.t.common.add),
      ),
    ),
  );
}

class _Device extends StatelessWidget {
  const _Device(this.row, {required this.self, required this.enabled, required this.duplicate});

  final SyncDevice row;
  final bool self;
  final bool enabled;
  final bool duplicate;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final deviceT = syncT.device;
    final sync = context.read<SyncCubit>();
    final type = deviceLabel(t, row.type);
    final name = duplicate ? '${row.name} · ${row.id.substring(0, 6)}' : row.name;
    final status =
        row.problem?.i18n(t) ??
        (row.connected
            ? deviceT.online
            : row.contact == null
            ? deviceT.unknown
            : deviceT.seen(time: contactTime(context, row.contact!)));

    return SaListTile(
      leading: SaIcon(
        icon: deviceIcon(row.type),
        color: row.problem != null
            ? context.colors.error
            : row.connected
            ? context.appColors.success
            : null,
      ),
      title: SaText(name),
      subtitle: SaText(self ? type : '$type · $status'),
      trailing: SaIconButton.standard(
        tooltip: self ? syncT.rename : deviceT.remove,
        icon: self ? AppIcons.edit : const SaIconSource.huge(HugeIconsStrokeRounded.userMinus01),
        onPressed: !enabled
            ? null
            : () async {
                if (self) {
                  final changed = await editName(context, row.name);
                  if (changed != null && changed != row.name && sync.state.member == row.id) {
                    if (context.mounted) await reportSync(context, sync.rename(changed));
                  }
                } else if (await confirmSync(
                  context,
                  title: deviceT.remove,
                  description: deviceT.removeBody(name: name),
                  accept: deviceT.remove,
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.userMinus01),
                  destructive: true,
                )) {
                  if (context.mounted) await reportSync(context, sync.remove(row.id));
                }
              },
      ),
    );
  }
}
