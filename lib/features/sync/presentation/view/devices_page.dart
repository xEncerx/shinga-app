import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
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
    return SaNavigationScaffold(
      appBar: AppBar(title: SaText(syncT.devices), leading: const SaBackButton()),
      body: BlocBuilder<SyncCubit, SyncState>(
        builder: (context, state) {
          final other = state.devices.where((d) => d.id != state.member);
          return SyncBody(
            child: Column(
              spacing: AppSpacing.s8,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.problem != null) SyncAlert(state),
                if (state.member != null)
                  SyncColumns(
                    first: Column(
                      spacing: AppSpacing.s8,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SaText(deviceT.local, style: AppTextStyle.titleSmall),
                        for (final row in state.devices.where((d) => d.id == state.member))
                          _Device(row, state),
                        const SizedBox(height: AppSpacing.s8),
                        SyncAction(
                          t.common.add,
                          AppIcons.add,
                          state.blocked || state.busy
                              ? null
                              : () => context.router.push(const SyncInviteRoute()),
                        ),
                      ],
                    ),
                    second: Column(
                      spacing: AppSpacing.s8,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (other.isNotEmpty)
                          SaText(deviceT.others, style: AppTextStyle.titleSmall),
                        for (final row in other) _Device(row, state),
                        if (state.failedPeers.isNotEmpty)
                          SaButton.outlined(
                            onPressed: state.busy ? null : context.read<SyncCubit>().retry,
                            label: SaText(t.common.retry),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Device extends StatelessWidget {
  const _Device(this.row, this.state);
  final SyncDevice row;
  final SyncState state;
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final syncT = t.sync;
    final deviceT = syncT.device;
    final self = row.id == state.member;
    final sync = context.read<SyncCubit>();
    final type = deviceLabel(t, row.type);
    final name = state.devices.where((d) => d.name == row.name).length > 1
        ? '${row.name} · ${row.id.substring(0, 6)}'
        : row.name;
    final status =
        row.problem?.i18n(t) ??
        (row.connected
            ? deviceT.online
            : row.contact == null
            ? deviceT.unknown
            : deviceT.seen(time: contactTime(context, row.contact!)));
    return SaListTile(
      leading: SaIcon(icon: deviceIcon(row.type)),
      title: SaText(name),
      subtitle: SaText(self ? type : '$type · $status'),
      trailing: SaIconButton.standard(
        tooltip: self ? syncT.rename : deviceT.remove,
        icon: self ? AppIcons.edit : const SaIconSource.huge(HugeIconsStrokeRounded.userMinus01),
        onPressed: state.busy || state.blocked
            ? null
            : () async {
                if (self) {
                  final changed = await editName(context, row.name);
                  if (changed != null && changed != row.name) await sync.rename(changed);
                } else if (await confirmSync(
                  context,
                  title: deviceT.remove,
                  description: deviceT.removeBody(name: name),
                  accept: deviceT.remove,
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.userMinus01),
                  destructive: true,
                )) {
                  await sync.remove(row.id);
                }
              },
      ),
    );
  }
}
