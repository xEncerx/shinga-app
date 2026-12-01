import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shinga/features/settings/domain/network_settings.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';

final class _Check implements NetworkCheck {
  final completer = Completer<bool>();
  bool cancelled = false;
  @override
  Future<bool> get result => completer.future;
  @override
  void cancel() => cancelled = true;
}

final class _Network implements NetworkSettings {
  final checks = <NetworkProxyMode, _Check>{};
  final applyDone = Completer<void>();
  int applyCalls = 0;
  @override
  NetworkProxyMode get mode => NetworkProxyMode.direct;
  @override
  String get customUrl => '';
  @override
  Future<void> refreshSystem() async {}
  @override
  void validateCustom(String customUrl) {
    if (customUrl.isEmpty) throw const FormatException();
  }

  @override
  NetworkCheck check(NetworkProxyMode mode, String customUrl) => checks[mode] = _Check();
  @override
  Future<void> apply(NetworkProxyMode mode, String customUrl) {
    applyCalls++;
    return applyDone.future;
  }
}

void main() {
  test('custom edits invalidate only the old custom check, even when it completes late', () async {
    final network = _Network();
    final owner = NetworkSettingsCubit(network);
    final custom = owner.check(NetworkProxyMode.custom, 'http://user:secret@example.org');
    final direct = owner.check(NetworkProxyMode.direct, '');
    final old = network.checks[NetworkProxyMode.custom]!;
    owner.editCustom();
    expect(old.cancelled, isTrue);
    old.completer.complete(true);
    network.checks[NetworkProxyMode.direct]!.completer.complete(false);
    await Future.wait([custom, direct]);
    expect(owner.state.checks.containsKey(NetworkProxyMode.custom), isFalse);
    expect(
      (owner.state.checks[NetworkProxyMode.direct]! as NetworkCheck$Result).connected,
      isFalse,
    );
    expect(owner.state.toString(), isNot(contains('secret')));
    await owner.close();
  });

  test('duplicate apply is rejected while the first write is pending', () async {
    final network = _Network();
    final owner = NetworkSettingsCubit(network);
    final first = owner.apply(NetworkProxyMode.custom, 'http://example.org');
    owner
      ..editCustom()
      ..editMode();
    expect(owner.state.apply, isA<NetworkApply$Pending>());
    await owner.apply(NetworkProxyMode.custom, 'http://example.org');
    expect(network.applyCalls, 1);
    expect(owner.state.apply, isA<NetworkApply$Pending>());
    network.applyDone.complete();
    await first;
    expect(owner.state.apply, isA<NetworkApply$Idle>());
    await owner.close();
  });
}
