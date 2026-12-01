import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/source_transfer/state/candidate/candidate_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Live confirmation of source identity and preserved personal data.
class TransferConfirmationDialog extends StatefulWidget {
  /// Uses the library's live committed projections.
  const TransferConfirmationDialog({
    required this.library,
    required this.destination,
    super.key,
  });

  /// Library application owning membership.
  final LibraryApplication library;

  /// Proposed destination.
  final LibraryKey destination;
  @override
  State<TransferConfirmationDialog> createState() => _TransferConfirmationDialogState();
}

class _TransferConfirmationDialogState extends State<TransferConfirmationDialog> {
  late final Stream<List<LibraryBookmark>> _bookmarks = widget.library.bookmarks.watch();

  String _sourceName(BuildContext context, LibraryKey key) =>
      context.deps.pluginManager.installed
          .where((plugin) => plugin.reference.pluginId == key.pluginId)
          .firstOrNull
          ?.manifest
          .name ??
      key.pluginId;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final d = t.titleDetail.transfer.transferDialog;

    return BlocBuilder<CandidateCubit, CandidateState>(
      builder: (context, candidate) {
        final entry = candidate is CandidateState$Ready ? candidate.origin : null;
        final unavailable = switch (candidate) {
          CandidateState$Loading() => t.titleDetail.transfer.loading,
          CandidateState$Failure() => t.titleDetail.transfer.failed,
          CandidateState$Ready(availability: CandidateAvailability.available) => null,
          CandidateState$Ready(availability: CandidateAvailability.current) =>
            t.titleDetail.transfer.same,
          CandidateState$Ready(availability: CandidateAvailability.occupied) =>
            t.titleDetail.transfer.occupied,
          CandidateState$Ready(availability: CandidateAvailability.missing) =>
            t.titleDetail.transfer.missing,
        };
        return SaAppDialog(
          title: SaText(d.title),
          scrollable: true,
          constraints: const BoxConstraints(maxWidth: 640),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (entry != null) ...[
                _SourceRow(
                  label: d.current,
                  name: _sourceName(context, entry.key),
                  identity: '${entry.key.pluginId} / ${entry.key.titleId}',
                ),
                const Center(
                  child: SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowDown01)),
                ),
              ],
              _SourceRow(
                label: d.destination,
                name: _sourceName(context, widget.destination),
                identity: '${widget.destination.pluginId} / ${widget.destination.titleId}',
              ),
              if (unavailable != null) ...[
                SaText(unavailable),
                if (candidate is CandidateState$Failure)
                  SaTextButton(
                    onPressed: context.read<CandidateCubit>().load,
                    child: SaText(t.common.retry),
                  ),
              ],
              const SizedBox(height: AppSpacing.s),
              if (entry != null)
                SaSectionCard(
                  headerLabel: SaText(d.userData),
                  headerIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.user02)),
                  child: StreamBuilder<List<LibraryBookmark>>(
                    stream: _bookmarks,
                    builder: (context, snapshot) {
                      final user = entry.userState;
                      final bookmark = snapshot.data
                          ?.where((item) => item.id == user.bookmarkId)
                          .firstOrNull;
                      final count = LibraryField.values
                          .where((field) => !entry.metadata.override(field).isInherited)
                          .length;
                      return Column(
                        children: [
                          _ValueRow(
                            icon: HugeIconsStrokeRounded.bookmark01,
                            label: d.bookmark,
                            value: bookmark?.i18n(t) ?? user.bookmarkId,
                          ),
                          _ValueRow(
                            icon: HugeIconsStrokeRounded.bookOpen01,
                            label: d.progress,
                            value:
                                '${d.chapter} ${user.chapter.isEmpty ? d.none : user.chapter}, ${d.volume} ${user.volume.isEmpty ? d.none : user.volume}',
                          ),
                          _ValueRow(
                            icon: HugeIconsStrokeRounded.star,
                            label: d.rating,
                            value: user.rating?.toString() ?? d.none,
                          ),
                          _ValueRow(
                            icon: HugeIconsStrokeRounded.note01,
                            label: d.note,
                            value: user.note.isEmpty ? d.none : d.present,
                          ),
                          _ValueRow(
                            icon: HugeIconsStrokeRounded.edit04,
                            label: d.overrides,
                            value: d.changes(count: count),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              const SizedBox(height: AppSpacing.m),
              _PreservationWarning(label: d.warning, message: d.preserved),
            ],
          ),
          actions: [
            SaTextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: SaText(t.common.cancel),
            ),
            SaPrimaryButton(
              onPressed: entry == null || entry.key == widget.destination || unavailable != null
                  ? null
                  : () {
                      final current = context.read<CandidateCubit>().state;
                      if (current is CandidateState$Ready &&
                          current.availability == CandidateAvailability.available &&
                          current.origin?.key == entry.key) {
                        Navigator.of(context).pop(entry.key);
                      }
                    },
              child: SaText(t.titleDetail.transfer.use),
            ),
          ],
        );
      },
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.label, required this.name, required this.identity});

  final String label;
  final String name;
  final String identity;

  @override
  Widget build(BuildContext context) => SaListTile(
    leading: const SaDecoratedIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.internet)),
    title: SaText('$label: $name', style: AppTextStyle.titleM),
    subtitle: SaText(identity),
    tileColor: Colors.transparent,
    contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
  );
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.icon, required this.label, required this.value});

  final List<List<dynamic>> icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SaListTile(
    leading: SaDecoratedIcon(icon: SaIconSource.huge(icon)),
    title: SaText(label, style: AppTextStyle.titleS),
    trailing: Expanded(
      child: SaText(value, textAlign: TextAlign.end, style: AppTextStyle.bodyBold),
    ),
    tileColor: Colors.transparent,
    contentPadding: EdgeInsets.zero,
  );
}

class _PreservationWarning extends StatelessWidget {
  const _PreservationWarning({required this.label, required this.message});

  final String label;
  final String message;

  @override
  Widget build(BuildContext context) {
    final color = context.appColors.warning;
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      padding: const EdgeInsets.all(AppSpacing.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.s,
        children: [
          Row(
            children: [
              SaIcon(icon: const SaIconSource.huge(HugeIconsStrokeRounded.alert02), color: color),
              const SizedBox(width: AppSpacing.s),
              Expanded(child: SaText(label, style: AppTextStyle.titleS)),
            ],
          ),
          SaText(message, style: AppTextStyle.body),
        ],
      ),
    );
  }
}
