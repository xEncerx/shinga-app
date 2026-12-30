import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Subscribe to the part of the shared session displayed by this region.
extension SyncSelection on BuildContext {
  /// Only rebuild when the selected projection changes.
  R selectSync<R>(R Function(SyncState) selectState) =>
      select<SyncCubit, R>((owner) => selectState(owner.state));
}

/// Deliver only this attempt's transient result, and only on its original page.
Future<bool> reportSync(
  BuildContext context,
  Future<SyncProblem?> attempt, {
  bool Function()? current,
}) async {
  final failure = await attempt;
  if (!context.mounted || current?.call() == false) return false;
  if (failure == null) return true;
  if (ModalRoute.isCurrentOf(context) == true && TickerMode.valuesOf(context).enabled) {
    ScaffoldMessengerHelper.showError(context: context, title: failure.i18n(context.t));
  }
  return false;
}

/// Shared compact workspace; keeps the bottom navigation clear while scrolling.
class SyncBody extends StatelessWidget {
  /// Uses the shared workspace width unless a focused task needs less space.
  const SyncBody({required this.child, this.width, this.center = false, super.key});

  /// Vertically center a short, focused task when space permits.
  final bool center;

  /// Body content.
  final Widget child;

  /// Optional narrower width for a focused task.
  final double? width;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: center ? constraints.maxHeight : 0),
        child: SafeArea(
          minimum: const EdgeInsets.all(AppSpacing.s16),
          child: Align(
            alignment: center ? Alignment.center : Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width ?? 880),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Pairs two related sections when both remain readable at the current scale.
/// The owning route, not a responsive branch, owns the active operation.
class SyncColumns extends StatelessWidget {
  /// In a compact window the first section precedes the second.
  const SyncColumns({
    required this.first,
    required this.second,
    this.alignment = WrapCrossAlignment.start,
    super.key,
  });

  /// Vertical alignment of side-by-side content.
  final WrapCrossAlignment alignment;

  /// Local context or the main action.
  final Widget first;

  /// Related controls or live results.
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide =
          constraints.maxWidth >=
          AppBreakpoints.tablet * MediaQuery.textScalerOf(context).scale(16) / 16;
      final width = wide ? (constraints.maxWidth - AppSpacing.s16) / 2 : constraints.maxWidth;
      return Wrap(
        spacing: AppSpacing.s16,
        runSpacing: AppSpacing.s16,
        crossAxisAlignment: alignment,
        children: [
          SizedBox(width: width, child: first),
          SizedBox(width: width, child: second),
        ],
      );
    },
  );
}

/// A global consequence dialog. Dismissal never submits a command.
Future<bool> confirmSync(
  BuildContext context, {
  required String title,
  required String description,
  required String accept,
  SaIconSource icon = const SaIconSource.huge(HugeIconsStrokeRounded.arrowReloadHorizontal),
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => SaAppDialog(
        icon: icon,
        title: SaText(title),
        content: SaText(description),
        scrollable: true,
        actions: [
          SaButton.text(
            onPressed: () => Navigator.pop(context, false),
            label: SaText(context.t.common.cancel),
          ),
          SaButton.filled(
            tone: destructive ? SaButtonTone.destructive : SaButtonTone.normal,
            onPressed: () => Navigator.pop(context, true),
            label: SaText(accept),
          ),
        ],
      ),
    ) ??
    false;

/// Recoverable condition, preserving access to independent local work.
class SyncAlert extends StatelessWidget {
  /// Shows the problem and only actions consistent with this state.
  const SyncAlert({super.key});

  @override
  Widget build(BuildContext context) {
    final (problem, blocked, canRecover, busy, retrying) = context.selectSync((state) {
      return (
        state.problem,
        state.blocked,
        state.canRecover,
        state.busy,
        state.operation == SyncOperation.retrying,
      );
    });
    if (problem == null) return const SizedBox.shrink();
    final t = context.t;
    final syncT = t.sync;
    final sync = context.read<SyncCubit>();
    return SaCard(
      color: context.colors.errorContainer,
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Column(
        spacing: AppSpacing.s8,
        children: [
          SaIcon(icon: AppIcons.info, color: context.colors.onErrorContainer),
          SaText(
            problem.i18n(t),
            textAlign: TextAlign.center,
            style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onErrorContainer),
          ),
          if (blocked || problem != SyncProblem.excluded)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                SaButton.text(
                  isLoading: retrying,
                  onPressed: busy ? null : () => reportSync(context, sync.retry()),
                  label: SaText(t.common.retry),
                ),
                if (canRecover && problem == SyncProblem.lost)
                  SaButton.text(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await confirmSync(
                              context,
                              title: syncT.reset,
                              description: syncT.resetBody,
                              accept: syncT.reset,
                              icon: const SaIconSource.huge(HugeIconsStrokeRounded.lockSync01),
                              destructive: true,
                            )) {
                              if (context.mounted) await reportSync(context, sync.reset());
                            }
                          },
                    label: SaText(syncT.reset),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Device platform hint, never a trusted identity.
String deviceLabel(Translations t, String? type) => switch (type) {
  'android' => 'Android',
  'desktop' => 'Windows',
  'server' => t.sync.device.server,
  _ => t.sync.device.generic,
};

/// Platform hints are optional; unknown peers get a neutral icon.
SaIconSource deviceIcon(String? type) => switch (type) {
  'android' => const SaIconSource.huge(HugeIconsStrokeRounded.smartPhone01),
  'desktop' => const SaIconSource.huge(HugeIconsStrokeRounded.computer),
  'server' => const SaIconSource.huge(HugeIconsStrokeRounded.serverStack01),
  _ => const SaIconSource.huge(HugeIconsStrokeRounded.computerPhoneSync),
};

/// Local date and clock time from an observed contact, not a discovery result.
String contactTime(BuildContext context, DateTime instant) {
  final local = instant.toLocal();
  final material = MaterialLocalizations.of(context);
  return '${material.formatShortDate(local)}, ${material.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
}

/// Edits a friendly name; blank and overlong names never reach the host.
Future<String?> editName(BuildContext context, String current) => showDialog<String>(
  context: context,
  builder: (_) => _EditName(current),
);

class _EditName extends StatefulWidget {
  const _EditName(this.name);

  final String name;

  @override
  State<_EditName> createState() => _EditNameState();
}

class _EditNameState extends State<_EditName> {
  late String _name = widget.name;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final commonT = t.common;
    final syncT = t.sync;
    return SaAppDialog(
      title: SaText(syncT.rename),
      scrollable: true,
      content: SaFormTextField(
        initialValue: widget.name,
        maxLength: 48,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: syncT.name,
          errorText: _name.isEmpty ? syncT.pair.required : null,
        ),
        onChanged: (v) => setState(() => _name = v.trim()),
        onSubmitted: (_) {
          if (_name.isNotEmpty) Navigator.pop(context, _name);
        },
      ),
      actions: [
        SaButton.text(onPressed: () => Navigator.pop(context), label: SaText(commonT.cancel)),
        SaButton.filled(
          onPressed: _name.isEmpty ? null : () => Navigator.pop(context, _name),
          label: SaText(commonT.save),
        ),
      ],
    );
  }
}
