import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocaleTag;
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/title_detail/presentation/source_transfer/state/candidate/candidate_controller.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Live confirmation of source identity and preserved personal data.
class TransferConfirmationDialog extends StatelessWidget {
  /// Uses the library's live committed projections.
  const TransferConfirmationDialog({required this.destination, super.key});

  /// Proposed destination.
  final SourceKey destination;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final transferT = t.titleDetail.transfer;
    final dialogT = transferT.transferDialog;
    final commonT = t.common;
    return BlocBuilder<CandidateCubit, CandidateState>(
      builder: (context, candidate) {
        final entry = candidate is CandidateState$Ready ? candidate.origin : null;
        final unavailable = switch (candidate) {
          CandidateState$Loading() => transferT.loading,
          CandidateState$Failure() => transferT.failed,
          CandidateState$Ready(:final availability) => availability.i18n(t),
        };
        return SaAppDialog(
          title: SaText(dialogT.title),
          insetPadding: const EdgeInsets.all(AppSpacing.s16),
          scrollable: true,
          content: SizedBox(
            width: 620,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.s16,
              children: [
                if (unavailable != null) SaText(unavailable),
                if (entry?.userState.progress.url?.isNotEmpty ?? false) const _LinkWarning(),
                if (candidate is CandidateState$Ready) ...[
                  _Comparison(origin: entry, destination: candidate.details),
                  if (entry != null) _PreservedData(entry: entry, bookmark: candidate.bookmark),
                ],
                if (candidate is CandidateState$Failure)
                  SaButton.text(
                    onPressed: context.read<CandidateCubit>().load,
                    label: SaText(commonT.retry),
                  ),
              ],
            ),
          ),
          actions: [
            SaButton.text(
              onPressed: () => Navigator.of(context).pop(),
              label: SaText(commonT.cancel),
            ),
            SaButton.filled(
              onPressed: entry == null || entry.key == destination || unavailable != null
                  ? null
                  : () {
                      final current = context.read<CandidateCubit>().state;
                      if (current is CandidateState$Ready &&
                          current.availability == CandidateAvailability.available &&
                          current.origin?.key == entry.key) {
                        Navigator.of(context).pop(entry.key);
                      }
                    },
              label: SaText(dialogT.confirm),
            ),
          ],
        );
      },
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.origin, required this.destination});

  final LibraryEntry? origin;
  final Snapshot destination;

  @override
  Widget build(BuildContext context) {
    final dialogT = context.t.titleDetail.transfer.transferDialog;
    final next = _SourceCard(
      label: dialogT.destination,
      data: TitleDetailData.source(destination).metadata,
    );
    final entry = origin;
    if (entry == null) return next;
    final current = _SourceCard(
      label: dialogT.current,
      data: TitleDetailData.saved(entry).metadata,
    );
    final wide = context.isTabletOrLarger;
    return Flex(
      direction: wide ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.s8,
      children: [
        if (wide) Expanded(child: current) else current,
        SaIcon(
          icon: wide
              ? AppIcons.forward
              : const SaIconSource.huge(HugeIconsStrokeRounded.arrowDown02),
          color: context.colors.primary,
        ),
        if (wide) Expanded(child: next) else next,
      ],
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.label, required this.data});

  final String label;
  final TitleDetailMetadata data;

  @override
  Widget build(BuildContext context) {
    final locale = LocaleTag.tryParse(context.t.$meta.locale.languageTag)!;
    final source = data.sourceDetails.key;
    final provider =
        context.deps.pluginManager.installed
            .where((plugin) => plugin.reference.pluginId == source.pluginId)
            .firstOrNull
            ?.manifest
            .name ??
        source.pluginId;
    final fill = data.isSaved
        ? context.colors.surfaceContainerHighest
        : context.colors.secondaryContainer;
    final ink = data.isSaved ? context.colors.onSurface : context.colors.onSecondaryContainer;
    return SaCard(
      color: fill,
      padding: const EdgeInsets.all(AppSpacing.s12),
      child: Row(
        spacing: AppSpacing.s12,
        children: [
          SizedBox(
            width: 56,
            child: LibraryCoverImage(
              cover: data.value(MetadataField.cover, locale),
              entryId: data.entryId,
              useCache: data.isSaved,
              decodeWidth: 256,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.s4,
              children: [
                SaText(label, style: AppTextStyle.labelMedium.copyWith(color: ink)),
                SaText(
                  data.value(MetadataField.title, locale)!,
                  style: AppTextStyle.titleMedium.copyWith(color: ink),
                ),
                SaText(provider, style: AppTextStyle.bodyMedium.copyWith(color: ink)),
                SelectionArea(
                  child: SaText(
                    '${source.pluginId} / ${source.titleId}',
                    style: AppTextStyle.bodySmall.copyWith(color: ink),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreservedData extends StatelessWidget {
  const _PreservedData({required this.entry, required this.bookmark});

  final LibraryEntry entry;
  final LibraryBookmark? bookmark;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final dialogT = t.titleDetail.transfer.transferDialog;
    final user = entry.userState;
    final progress = user.progress.i18n(t);
    final overrides = MetadataField.values.any(
      (field) => !entry.metadata.override(field).isInherited,
    );
    return SaSection(
      title: SaText(dialogT.userData, style: AppTextStyle.titleMedium),
      child: Column(
        spacing: AppSpacing.s12,
        children: [
          _ValueRow(
            label: dialogT.bookmark,
            value: bookmark?.i18n(t) ?? user.bookmarkId,
            icon: bookmark?.icon,
            color: bookmark == null ? null : Color(bookmark!.argb),
          ),
          _ValueRow(label: dialogT.progress, value: progress.isEmpty ? dialogT.none : progress),
          _ValueRow(
            label: dialogT.rating,
            value: user.rating?.toString() ?? dialogT.none,
            icon: user.rating == null ? null : const SaIconSource.huge(HugeIconsStrokeRounded.star),
            color: context.appColors.ratingColor,
          ),
          _ValueRow(label: dialogT.note, value: user.note.isEmpty ? dialogT.none : dialogT.present),
          _ValueRow(label: dialogT.overrides, value: overrides ? dialogT.present : dialogT.none),
        ],
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value, this.icon, this.color});

  final String label;
  final String value;
  final SaIconSource? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    spacing: AppSpacing.s8,
    children: [
      Expanded(
        child: SaText(
          label,
          style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ),
      Flexible(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.s4,
          children: [
            if (icon != null) SaIcon(icon: icon!, color: color, size: 18),
            Flexible(
              child: SaText(
                value,
                textAlign: TextAlign.end,
                style: AppTextStyle.bodyMedium.emphasized,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _LinkWarning extends StatelessWidget {
  const _LinkWarning();

  @override
  Widget build(BuildContext context) {
    final dialogT = context.t.titleDetail.transfer.transferDialog;
    final color = context.appColors.onWarningContainer;
    return SaCard(
      color: context.appColors.warningContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.s12,
        children: [
          SaIcon(icon: AppIcons.warning, color: color),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.s4,
              children: [
                SaText(dialogT.warning, style: AppTextStyle.titleSmall.copyWith(color: color)),
                SaText(dialogT.preserved, style: AppTextStyle.bodyMedium.copyWith(color: color)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
