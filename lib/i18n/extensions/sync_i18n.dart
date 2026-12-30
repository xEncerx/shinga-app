import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/state/sync_controller.dart';
import 'package:shinga/i18n/translations.g.dart';

/// Local host status without promising global convergence.
extension SyncStatusX on SyncStatus {
  /// Returns a localized status title.
  String i18n(Translations t) {
    final statusT = t.sync.status;
    return switch (this) {
      SyncStatus.off => statusT.off,
      SyncStatus.waiting => statusT.waiting,
      SyncStatus.offline => statusT.offline,
      SyncStatus.exchanging => statusT.exchanging,
      SyncStatus.absent => statusT.absent,
      SyncStatus.synchronized => statusT.synchronized,
      SyncStatus.partial => statusT.partial,
      SyncStatus.blocked => statusT.blocked,
    };
  }
}

/// Actionable errors without raw platform or enrollment details.
extension SyncProblemX on SyncProblem {
  /// Describes a setup failure without referring to a device invitation.
  String serverMessage(Translations t, {required bool recovering, required bool pasting}) {
    final serverT = t.sync.server;
    return switch (this) {
      SyncProblem.trust || SyncProblem.lost => serverT.trust,
      SyncProblem.expired => recovering ? serverT.retryExpired : serverT.expired,
      SyncProblem.invalid when pasting && !recovering => serverT.invalid,
      SyncProblem.rejected => serverT.rejected,
      SyncProblem.invalid || SyncProblem.offline || SyncProblem.uncertain => serverT.failed,
      _ => i18n(t),
    };
  }

  /// Returns a localized recovery action.
  String i18n(Translations t) {
    final problemT = t.sync.problem;
    return switch (this) {
      SyncProblem.locked => problemT.locked,
      SyncProblem.lost => problemT.lost,
      SyncProblem.excluded => problemT.excluded,
      SyncProblem.trust => problemT.trust,
      SyncProblem.invalid => problemT.invalid,
      SyncProblem.expired => problemT.expired,
      SyncProblem.rejected => problemT.rejected,
      SyncProblem.uncertain => problemT.uncertain,
      SyncProblem.offline => problemT.offline,
      SyncProblem.incompatible => problemT.incompatible,
      SyncProblem.full => problemT.full,
      SyncProblem.storage => problemT.storage,
      SyncProblem.stale => problemT.stale,
      SyncProblem.clock => problemT.clock,
      SyncProblem.interrupted => problemT.interrupted,
    };
  }
}
