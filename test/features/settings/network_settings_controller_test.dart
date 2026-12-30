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
  NetworkProxyMode mode = NetworkProxyMode.direct;
  @override
  String customUrl = '';
  @override
  Future<void> refreshSystem() async {
    appliedSystemProxy = systemProxy;
  }

  String systemProxy = 'first.example.org';
  String? appliedSystemProxy;
  @override
  void validateCustom(String customUrl) {
    if (customUrl.isEmpty) throw const FormatException();
  }

  @override
  NetworkCheck check(NetworkProxyMode mode, String customUrl) => checks[mode] = _Check();
  @override
  Future<void> apply(NetworkProxyMode mode, String customUrl) {
    applyCalls++;
    return applyDone.future.then((_) {
      this.mode = mode;
      this.customUrl = customUrl;
    });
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

  test('changing a custom address is dirty only when using custom routing', () async {
    final network = _Network()
      ..mode = NetworkProxyMode.custom
      ..customUrl = 'http://example.org:8080';
    final owner = NetworkSettingsCubit(network);
    addTearDown(owner.close);
    expect(owner.differs(NetworkProxyMode.custom, network.customUrl), isFalse);
    await owner.apply(NetworkProxyMode.custom, network.customUrl);
    expect(network.applyCalls, 0);
    expect(owner.differs(NetworkProxyMode.custom, 'http://example.org:8081'), isTrue);
    network.mode = NetworkProxyMode.direct;
    expect(owner.differs(NetworkProxyMode.direct, 'discarded draft'), isFalse);
  });

  test('superseded checks and completions after disposal cannot replace a result', () async {
    final network = _Network();
    final owner = NetworkSettingsCubit(network);
    final first = owner.check(NetworkProxyMode.direct, '');
    final old = network.checks[NetworkProxyMode.direct]!;
    final second = owner.check(NetworkProxyMode.direct, '');
    expect(old.cancelled, isTrue);
    network.checks[NetworkProxyMode.direct]!.completer.complete(true);
    await second;
    old.completer.complete(false);
    await first;
    expect(owner.state.checks[NetworkProxyMode.direct], const NetworkCheck$Result(true));
    final last = owner.check(NetworkProxyMode.system, '');
    final pending = network.checks[NetworkProxyMode.system]!;
    await owner.close();
    expect(pending.cancelled, isTrue);
    pending.completer.complete(true);
    await last;
    expect(owner.state.checks[NetworkProxyMode.system], isA<NetworkCheck$Pending>());
  });

  test('reopening during Apply observes the submitted policy and its eventual commit', () async {
    final network = _Network();
    final owner = NetworkSettingsCubit(network);
    addTearDown(owner.close);
    owner.enterEditor();
    expect(network.appliedSystemProxy, 'first.example.org');
    const address = 'http://user:secret@example.org:8080';
    final write = owner.apply(NetworkProxyMode.custom, address);
    owner.releaseEditor();
    network.systemProxy = 'second.example.org';
    owner.enterEditor();
    expect(network.appliedSystemProxy, 'second.example.org');
    expect(owner.state.apply, isA<NetworkApply$Pending>());
    expect(owner.state.toString(), isNot(contains('secret')));
    expect(owner.initialMode, NetworkProxyMode.custom);
    expect(owner.initialUrl, address);
    expect(owner.differs(owner.initialMode, owner.initialUrl), isTrue);
    network.applyDone.complete();
    await write;
    expect(owner.state.apply, isA<NetworkApply$Idle>());
    expect(owner.initialMode, NetworkProxyMode.custom);
    expect(owner.differs(NetworkProxyMode.custom, address), isFalse);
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
