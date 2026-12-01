import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/features/library/library.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/title_detail/presentation/presentation.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Source-only candidate preview.
@RoutePage()
class TransferCandidatePage extends StatelessWidget {
  /// Opens a selected source title.
  const TransferCandidatePage({required this.reference, super.key});

  /// Source identity to acquire.
  final SourceTitleReference reference;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => CandidateCubit(
      context.deps.sourceCatalog,
      context.deps.library,
      context.read<TransferCubit>().id,
      reference,
    ),
    child: const _CandidateBody(),
  );
}

class _CandidateBody extends StatelessWidget {
  const _CandidateBody();

  Future<void> _confirm(BuildContext context) async {
    final transfer = context.read<TransferCubit>();
    final candidate = context.read<CandidateCubit>();
    if (!transfer.beginConfirmation()) return;
    final origin = await showDialog<LibraryKey>(
      context: context,
      builder: (_) => BlocProvider.value(
        value: candidate,
        child: TransferConfirmationDialog(
          library: transfer.library,
          destination: candidate.key,
        ),
      ),
    );
    final current = candidate.state;
    if (origin != null &&
        context.mounted &&
        current is CandidateState$Ready &&
        current.availability == CandidateAvailability.available &&
        current.origin?.key == origin) {
      await transfer.transfer(candidate.key, origin);
    } else if (!transfer.isClosed) {
      transfer.cancelConfirmation();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return BlocListener<TransferCubit, TransferState>(
      listener: (context, state) {
        if (state case TransferState$Failure(:final error)) {
          final message = switch (error) {
            LibraryTargetOccupied() => t.titleDetail.transfer.occupied,
            LibraryEntryMissing() => t.titleDetail.transfer.missing,
            LibraryOriginChanged failure => failure.toMessage(t).title,
            LibraryBindingChanged failure => failure.toMessage(t).title,
            _ => t.titleDetail.transfer.failed,
          };
          ScaffoldMessengerHelper.showMessage(context: context, title: message);
        }
      },
      child: BlocBuilder<TransferCubit, TransferState>(
        builder: (context, transfer) => PopScope(
          canPop: transfer is! TransferState$Pending,
          child: BlocBuilder<CandidateCubit, CandidateState>(
            builder: (context, state) => switch (state) {
              CandidateState$Loading() => const TitleDetailPlaceholder.loading(),
              CandidateState$Failure() => TitleDetailPlaceholder.error(
                title: t.titleDetail.transfer.failed,
                retryLabel: t.common.retry,
                onRetry: context.read<CandidateCubit>().load,
              ),
              CandidateState$Ready() => _CandidateDetails(
                state: state,
                onConfirm: () => _confirm(context),
              ),
            },
          ),
        ),
      ),
    );
  }
}

class _CandidateDetails extends StatelessWidget {
  const _CandidateDetails({required this.state, required this.onConfirm});

  final CandidateState$Ready state;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final label = switch (state.availability) {
      CandidateAvailability.available => null,
      CandidateAvailability.current => t.titleDetail.transfer.same,
      CandidateAvailability.occupied => t.titleDetail.transfer.occupied,
      CandidateAvailability.missing => t.titleDetail.transfer.missing,
    };
    final data = TitleDetailData.source(state.details).metadata;
    return BlocBuilder<TransferCubit, TransferState>(
      builder: (context, transfer) {
        final pending = transfer is TransferState$Pending || transfer is TransferState$Confirming;
        final action = Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.s,
            children: [
              SaPrimaryButton(
                isLoading: transfer is TransferState$Pending,
                onPressed: label == null && !pending ? onConfirm : null,
                child: SaText(
                  t.titleDetail.transfer.use,
                  textAlign: TextAlign.center,
                ),
              ),
              if (label != null) ...[
                SaText(label, textAlign: TextAlign.center),
              ],
            ],
          ),
        );
        return context.isTabletOrLarger
            ? TitleDetailWideLayout(data: data, candidateAction: action)
            : TitleDetailNarrowLayout(data: data, candidateAction: action);
      },
    );
  }
}
