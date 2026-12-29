import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared compact workspace; keeps the bottom navigation clear while scrolling.
class SyncBody extends StatelessWidget {
  /// Uses a single column unless the dashboard supplies a wider constraint.
  const SyncBody({required this.child, this.width = 920, super.key});

  /// Body content.
  final Widget child;

  /// Maximum working width.
  final double width;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Padding(padding: const EdgeInsets.all(AppSpacing.m), child: child),
        ),
      ),
    ),
  );
}

/// Pairs two related sections when both remain readable at the current scale.
/// The owning route, not a responsive branch, owns the active operation.
class SyncColumns extends StatelessWidget {
  /// In a compact window the first section precedes the second.
  const SyncColumns({required this.first, required this.second, super.key});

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
      if (!wide) {
        return Column(
          spacing: AppSpacing.l,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, second],
        );
      }
      return Row(
        spacing: AppSpacing.l,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          Expanded(child: second),
        ],
      );
    },
  );
}

/// Prominent expressive action with wrapping text.
class SyncAction extends StatelessWidget {
  /// Creates a primary action.
  const SyncAction(this.label, this.icon, this.action, {super.key});

  /// Localized action name.
  final String label;

  /// Action icon.
  final IconData icon;

  /// Null while unavailable.
  final VoidCallback? action;
  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: action,
    style: FilledButton.styleFrom(sizeVariant: ButtonSizeVariant.medium),
    icon: Icon(icon),
    label: SaText(label),
  );
}

/// A global consequence dialog. Dismissal never submits a command.
Future<bool> confirmSync(
  BuildContext context, {
  required String title,
  required String description,
  required String accept,
  IconData icon = Icons.sync,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => SaAppDialog(
        icon: SaIconSource.material(icon),
        title: SaText(title),
        content: SaText(description),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: SaText(context.t.common.cancel),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: context.colors.error,
                    foregroundColor: context.colors.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: SaText(accept),
          ),
        ],
      ),
    ) ??
    false;

/// Recoverable condition, preserving access to independent local work.
class SyncAlert extends StatelessWidget {
  /// Shows the problem and only actions consistent with this state.
  const SyncAlert(this.state, {super.key});

  /// Live host view.
  final SyncState state;
  @override
  Widget build(BuildContext context) {
    final problem = state.problem;
    if (problem == null) return const SizedBox.shrink();
    final t = context.t;
    final syncT = t.sync;
    final sync = context.read<SyncCubit>();
    return Card(
      color: context.colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.m),
        child: Column(
          spacing: AppSpacing.s,
          children: [
            Icon(Icons.info_outline, color: context.colors.onErrorContainer),
            SaText(
              problem.i18n(t),
              textAlign: TextAlign.center,
              style: AppTextStyle.bodyL.copyWith(color: context.colors.onErrorContainer),
            ),
            if (state.blocked || state.enabled || state.joining)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: state.busy ? null : sync.retry,
                    child: SaText(t.common.retry),
                  ),
                  if (state.canRecover && problem == SyncProblem.lost)
                    TextButton(
                      onPressed: state.busy
                          ? null
                          : () async {
                              if (await confirmSync(
                                context,
                                title: syncT.reset,
                                description: syncT.resetBody,
                                accept: syncT.reset,
                                icon: Icons.lock_reset,
                                destructive: true,
                              )) {
                                await sync.reset();
                              }
                            },
                      child: SaText(syncT.reset),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Device platform hint, never a trusted identity.
String deviceLabel(Translations t, String? type) => switch (type) {
  'android' => 'Android',
  'desktop' => 'Windows',
  _ => t.sync.device.generic,
};

/// Platform hints are optional; unknown peers get a neutral icon.
IconData deviceIcon(String? type) => switch (type) {
  'android' => Icons.phone_android,
  'desktop' => Icons.desktop_windows,
  _ => Icons.devices,
};

/// Local date and clock time from an observed contact, not a discovery result.
String contactTime(BuildContext context, DateTime instant) {
  final local = instant.toLocal();
  final material = MaterialLocalizations.of(context);
  return '${material.formatShortDate(local)}, ${material.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
}

/// Edits a friendly name; blank and overlong names never reach the host.
Future<String?> editName(BuildContext context, String current) => showSaAdaptiveSurface<String>(
  context: context,
  barrierLabel: context.t.common.close,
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
    return SaAdaptiveSurface(
      title: t.sync.rename,
      closeLabel: commonT.close,
      content: TextFormField(
        initialValue: widget.name,
        maxLength: 48,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(labelText: t.sync.name),
        onChanged: (v) => setState(() => _name = v.trim()),
        onFieldSubmitted: (_) {
          if (_name.isNotEmpty) Navigator.pop(context, _name);
        },
      ),
      actions: [
        FilledButton(
          onPressed: _name.isEmpty ? null : () => Navigator.pop(context, _name),
          child: SaText(commonT.save),
        ),
      ],
    );
  }
}
