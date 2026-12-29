import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga_cloud/shinga_cloud.dart';

void main() {
  test('unavailable members are neutral without suppressing command feedback', () {
    for (final route in [null, TrustFailure.disconnected, TrustFailure.capacity]) {
      expect(SyncProblem.forPeer(route, null), isNull);
      for (final failure in [ExchangeFailure.disconnected, ExchangeFailure.timeout]) {
        expect(SyncProblem.forPeer(route, PeerState$Failed(failure)), isNull);
        expect(SyncProblem.from(failure), SyncProblem.offline);
      }
    }
    expect(SyncProblem.from(TrustFailure.disconnected), SyncProblem.offline);
  });

  test('temporary retries cannot obscure an unresolved peer fault', () {
    for (final (failure, problem) in [
      (ExchangeFailure.clock, SyncProblem.clock),
      (ExchangeFailure.incompatible, SyncProblem.incompatible),
      (ExchangeFailure.unauthorized, SyncProblem.trust),
      (ExchangeFailure.exhausted, SyncProblem.full),
      (ExchangeFailure.storage, SyncProblem.storage),
      (ExchangeFailure.invalid, SyncProblem.interrupted),
    ]) {
      expect(SyncProblem.forPeer(TrustFailure.disconnected, PeerState$Failed(failure)), problem);
    }
    expect(
      SyncProblem.forPeer(TrustFailure.endpoint, const PeerState$Failed(ExchangeFailure.timeout)),
      SyncProblem.trust,
    );
    expect(
      SyncProblem.forPeer(
        null,
        const PeerState$Failed(
          ExchangeFailure.disconnected,
          releaseFailure: ExchangeFailure.cleanup,
        ),
      ),
      SyncProblem.interrupted,
    );
  });
}
